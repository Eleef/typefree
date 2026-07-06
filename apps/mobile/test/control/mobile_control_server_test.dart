import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/control/mobile_automation_controller.dart';
import 'package:mobile/core/control/mobile_control_server.dart';
import 'package:mobile/core/protocol/codec.dart';
import 'package:mobile/core/protocol/message_models.dart';
import 'package:mobile/core/services/pc_link_client.dart';
import 'package:mobile/core/services/speech_engine.dart';
import 'package:mobile/features/speech_input/speech_session_controller.dart';
import 'package:mobile/features/speech_input/speech_session_state.dart';
import 'package:mobile/features/speech_input/transcript_composer.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  SharedPreferences.setMockInitialValues(<String, Object>{});

  const protocolCodec = PairingProtocolCodec();

  test(
    'health and send-text routes stay available on the loopback automation server',
    () async {
      final pairingClient = _RecordingPairingClient();
      final server = MobileControlServer(
        controller: MobileAutomationController(
          protocolCodec: protocolCodec,
          pairingClient: pairingClient,
        ),
        enabledOverride: true,
        portOverride: 0,
      );
      addTearDown(() async {
        await server.close();
      });

      server.startIfEnabled();
      final port = await _waitForBoundPort(server);
      final httpClient = HttpClient();
      addTearDown(() {
        httpClient.close(force: true);
      });

      final health = await _requestJson(
        httpClient,
        'GET',
        Uri.parse('http://127.0.0.1:$port/health'),
      );
      expect(health['status'], 'ok');
      expect(health['surface'], 'mobile-control');

      final sendResult = await _requestJson(
        httpClient,
        'POST',
        Uri.parse('http://127.0.0.1:$port/bridge/send-text'),
        body: jsonEncode(<String, Object?>{'text': 'hello_from_server'}),
      );
      expect(pairingClient.lastSentText, 'hello_from_server');
      expect(sendResult['issue'], BridgeSendIssue.accepted.name);
      expect(sendResult['ack_seq'], 4);
    },
  );

  test(
    'speech endpoints expose state, simulate-final, and confirm-send',
    () async {
      final pairingClient = _RecordingPairingClient();
      final speechController = SpeechSessionController(
        speechEngine: const _InertSpeechEngine(),
        pairingClient: pairingClient,
        transcriptComposer: _FixedTranscriptComposer(),
      );
      final server = MobileControlServer(
        controller: MobileAutomationController(
          protocolCodec: protocolCodec,
          pairingClient: pairingClient,
          speechSessionController: speechController,
        ),
        enabledOverride: true,
        portOverride: 0,
      );
      addTearDown(() async {
        await server.close();
        speechController.dispose();
      });

      server.startIfEnabled();
      final port = await _waitForBoundPort(server);
      final httpClient = HttpClient();
      addTearDown(() {
        httpClient.close(force: true);
      });

      final initial = await _requestJson(
        httpClient,
        'GET',
        Uri.parse('http://127.0.0.1:$port/speech/state'),
      );
      expect(initial['status'], 'ok');
      expect(
        (initial['speech'] as Map)['status'],
        anyOf(
          SpeechSessionStatus.checking.name,
          SpeechSessionStatus.ready.name,
        ),
      );

      final staged = await _requestJson(
        httpClient,
        'POST',
        Uri.parse('http://127.0.0.1:$port/speech/simulate-final'),
        body: jsonEncode(<String, Object?>{'text': ' synthetic final '}),
      );
      expect(staged['status'], 'staged');
      expect((staged['speech'] as Map)['candidate'], 'synthetic final');

      final confirmed = await _requestJson(
        httpClient,
        'POST',
        Uri.parse('http://127.0.0.1:$port/speech/confirm-send'),
      );
      expect(confirmed['issue'], BridgeSendIssue.accepted.name);
      expect(pairingClient.lastSentText, 'synthetic final');
      expect(
        (confirmed['speech'] as Map)['send_stage'],
        SpeechSendStage.delivered.name,
      );
    },
  );

  test('send-text rejects empty text with a stable 400 response', () async {
    final server = MobileControlServer(
      controller: MobileAutomationController(
        protocolCodec: protocolCodec,
        pairingClient: _RecordingPairingClient(),
      ),
      enabledOverride: true,
      portOverride: 0,
    );
    addTearDown(() async {
      await server.close();
    });

    server.startIfEnabled();
    final port = await _waitForBoundPort(server);
    final httpClient = HttpClient();
    addTearDown(() {
      httpClient.close(force: true);
    });

    final response = await _requestResponse(
      httpClient,
      'POST',
      Uri.parse('http://127.0.0.1:$port/bridge/send-text'),
      body: jsonEncode(<String, Object?>{'text': '   '}),
    );
    final payload = await _readResponseJson(response);

    expect(response.statusCode, HttpStatus.badRequest);
    expect(payload['error'], 'bridge send-text expects a non-empty text field');
  });

  test('server can restart on the same instance after close', () async {
    final server = MobileControlServer(
      controller: MobileAutomationController(
        protocolCodec: protocolCodec,
        pairingClient: _RecordingPairingClient(),
      ),
      enabledOverride: true,
      portOverride: 0,
    );
    addTearDown(() async {
      await server.close();
    });

    server.startIfEnabled();
    final firstPort = await _waitForBoundPort(server);
    await server.close();

    server.startIfEnabled();
    final secondPort = await _waitForBoundPort(server);

    expect(firstPort, isNonZero);
    expect(secondPort, isNonZero);
  });
}

Future<int> _waitForBoundPort(
  MobileControlServer server, {
  Duration timeout = const Duration(seconds: 3),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    final port = server.boundPort;
    if (port > 0) {
      return port;
    }
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  throw StateError('mobile control server did not bind before timeout');
}

Future<Map<String, Object?>> _requestJson(
  HttpClient httpClient,
  String method,
  Uri uri, {
  String? body,
}) async {
  final response = await _requestResponse(httpClient, method, uri, body: body);
  return _readResponseJson(response);
}

Future<HttpClientResponse> _requestResponse(
  HttpClient httpClient,
  String method,
  Uri uri, {
  String? body,
}) async {
  final request = await httpClient.openUrl(method, uri);
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(body);
  }
  return request.close();
}

Future<Map<String, Object?>> _readResponseJson(
  HttpClientResponse response,
) async {
  final rawBody = await utf8.decoder.bind(response).join();
  final decoded = jsonDecode(rawBody);
  return decoded as Map<String, Object?>;
}

class _InertSpeechEngine implements SpeechEngine {
  const _InertSpeechEngine();

  @override
  Stream<SpeechEngineEvent> get events => const Stream.empty();

  @override
  Future<void> dispose() async {}

  @override
  Future<SpeechAvailability> inspectAvailability() async {
    return const SpeechAvailability(
      permissionStatus: SpeechPermissionStatus.granted,
      recognizerAvailable: true,
      supportsOnDevice: true,
      note: 'automation',
      selectedMode: SpeechRecognizerMode.onDevice,
    );
  }

  @override
  Future<void> openApplicationSettings() async {}

  @override
  Future<SpeechPermissionStatus> requestMicrophonePermission() async {
    return SpeechPermissionStatus.granted;
  }

  @override
  Future<SpeechStartReceipt> startForegroundRecognition() async {
    return const SpeechStartReceipt(
      modeUsed: SpeechRecognizerMode.onDevice,
      note: 'automation inert start',
    );
  }

  @override
  Future<void> stopRecognition() async {}
}

class _FixedTranscriptComposer extends TranscriptComposer {
  @override
  TranscriptSnapshot get snapshot =>
      const TranscriptSnapshot(partialTranscript: '', finalTranscript: '');
}

class _RecordingPairingClient implements PairingClient {
  String? lastSentText;

  @override
  Stream<PairingApproval> get approvals => const Stream.empty();

  @override
  Stream<BridgeConnectionState> get connectionStates => const Stream.empty();

  @override
  BridgeConnectionState get currentConnectionState =>
      BridgeConnectionState.connected(
        note: 'ready',
        pcName: 'Desktop Harness',
        endpoint: Uri.parse('wss://127.0.0.1:38473/ws'),
        sessionId: '11111111-1111-4111-8111-111111111111',
        lastAckSeq: 2,
      );

  @override
  Future<void> clearPendingPairing() async {}

  @override
  Future<void> dispose() async {}

  @override
  Stream<PairingTransportException> get failures => const Stream.empty();

  @override
  Future<void> restoreTrustedSession() async {}

  @override
  Future<BridgeSendResult> sendConfirmedText(String text) async {
    lastSentText = text;
    return const BridgeSendResult(
      issue: BridgeSendIssue.accepted,
      requestId: '22222222-2222-4222-8222-222222222222',
      message: 'accepted',
      attempts: 1,
      retryable: false,
      ackSeq: 4,
    );
  }

  @override
  Future<PairingSubmissionReceipt> submitPairRequest(
    PairingQrPayload payload,
  ) async {
    return PairingSubmissionReceipt(
      pcName: payload.pcName,
      endpoint: Uri.parse(payload.endpoint),
      requestedAt: DateTime.utc(2026, 4, 11, 10),
    );
  }
}
