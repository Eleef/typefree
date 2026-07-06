import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/app.dart';
import 'package:mobile/app/dependencies.dart';
import 'package:mobile/core/control/mobile_automation_controller.dart';
import 'package:mobile/core/protocol/codec.dart';
import 'package:mobile/core/protocol/message_models.dart';
import 'package:mobile/core/services/pc_link_client.dart';
import 'package:mobile/core/services/speech_engine.dart';
import 'package:mobile/features/pairing/pairing_controller.dart';
import 'package:mobile/features/speech_input/speech_session_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('renders the speech-first mobile shell', (tester) async {
    final pairingClient = _IdlePairingClient();
    final speechController = SpeechSessionController(
      speechEngine: _BootstrapSpeechEngine(),
      pairingClient: pairingClient,
    );
    final dependencies = AppDependencies(
      appVersion: '0.1.0+1',
      pairingController: PairingController(
        protocolCodec: const PairingProtocolCodec(),
        pairingClient: pairingClient,
        disposePairingClient: false,
        restoreTrustedSessionOnInit: false,
      ),
      speechSessionController: speechController,
      mobileAutomationController: MobileAutomationController(
        protocolCodec: const PairingProtocolCodec(),
        pairingClient: pairingClient,
        speechSessionController: speechController,
      ),
      pairingScannerBuilder: ({required onValueDetected, bool enabled = true}) {
        return const ColoredBox(
          key: ValueKey<String>('fake-scanner'),
          color: Color(0xFF10343A),
        );
      },
    );

    await tester.pumpWidget(
      VoiceInputBridgeMobileApp(dependencies: dependencies),
    );
    await tester.pump();

    expect(find.text('输入桥接'), findsOneWidget);
    expect(find.text('按住说话'), findsOneWidget);
    expect(find.text('发送 / 同步到 Windows'), findsOneWidget);
    expect(find.byIcon(Icons.settings_outlined), findsWidgets);
  });
}

class _IdlePairingClient implements PairingClient {
  @override
  Future<void> clearPendingPairing() async {}

  @override
  Future<void> dispose() async {}

  @override
  Stream<PairingTransportException> get failures =>
      const Stream<PairingTransportException>.empty();

  @override
  Stream<PairingApproval> get approvals =>
      const Stream<PairingApproval>.empty();

  @override
  Stream<BridgeConnectionState> get connectionStates =>
      const Stream<BridgeConnectionState>.empty();

  @override
  BridgeConnectionState get currentConnectionState =>
      BridgeConnectionState.unpaired();

  @override
  Future<PairingSubmissionReceipt> submitPairRequest(PairingQrPayload payload) {
    throw UnimplementedError('Not used in app bootstrap test.');
  }

  @override
  Future<void> restoreTrustedSession() async {}

  @override
  Future<BridgeSendResult> sendConfirmedText(String text) async {
    throw UnimplementedError('Not used in app bootstrap test.');
  }
}

class _BootstrapSpeechEngine implements SpeechEngine {
  final StreamController<SpeechEngineEvent> _events =
      StreamController<SpeechEngineEvent>.broadcast();

  @override
  Stream<SpeechEngineEvent> get events => _events.stream;

  @override
  Future<void> dispose() async {
    await _events.close();
  }

  @override
  Future<SpeechAvailability> inspectAvailability() async {
    return const SpeechAvailability(
      permissionStatus: SpeechPermissionStatus.granted,
      recognizerAvailable: true,
      supportsOnDevice: true,
      selectedMode: SpeechRecognizerMode.onDevice,
      note: 'The speech bridge is ready on this test device.',
    );
  }

  @override
  Future<SpeechPermissionStatus> requestMicrophonePermission() async {
    return SpeechPermissionStatus.granted;
  }

  @override
  Future<void> openApplicationSettings() async {}

  @override
  Future<SpeechStartReceipt> startForegroundRecognition() async {
    return const SpeechStartReceipt(
      modeUsed: SpeechRecognizerMode.onDevice,
      note: 'Speech bridge started in the test harness.',
    );
  }

  @override
  Future<void> stopRecognition() async {}
}
