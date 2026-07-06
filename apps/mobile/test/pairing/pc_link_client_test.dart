import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/protocol/codec.dart';
import 'package:mobile/core/protocol/error_codes.dart';
import 'package:mobile/core/protocol/message_models.dart';
import 'package:mobile/core/services/pc_link_client.dart';
import 'package:mobile/core/services/pairing_compatibility.dart';
import 'package:mobile/core/services/secure_pairing_store.dart';

void main() {
  const codec = PairingProtocolCodec();
  final hasTlsFixtures =
      File('test/fixtures/tls/desktop-cert.pem').existsSync() &&
      File('test/fixtures/tls/desktop-key.pem').existsSync();

  if (!hasTlsFixtures) {
    test(
      'PcLinkClient TLS fixture tests require local test certificates',
      () {},
      skip: true,
    );
    return;
  }

  group('PcLinkClient', () {
    test('sends a pair_request over WSS after pin verification', () async {
      final server = await _SecureWebSocketHarness.start();
      addTearDown(server.close);
      final client = PcLinkClient(
        stateStore: _InMemoryPairingStateStore(),
        protocolCodec: codec,
        appVersion: '0.1.0+1',
      );
      addTearDown(client.dispose);

      final receipt = await client.submitPairRequest(server.qrPayload());
      final payload = await server.nextClientMessage();
      final requestPayload = payload['payload'] as Map<String, Object?>;

      expect(receipt.pcName, 'Desktop Harness');
      expect(payload['type'], 'pair_request');
      expect(payload['device_id'], 'c26fe4a9-c426-4f6f-8d4e-94f55979e7e1');
      expect(requestPayload['phone_name'], 'Android-LAB');
      expect(requestPayload['phone_pubkey'], 'dGVzdC1wdWJrZXk');
      expect(requestPayload['pair_token'], 'pairing-token-voiceinputbridge');
      expect(requestPayload['challenge'], 'desktop-challenge-value');
      expect(requestPayload['app_version'], '0.1.0+1');
    });

    test('rejects a mismatched TLS pin', () async {
      final server = await _SecureWebSocketHarness.start();
      addTearDown(server.close);
      final client = PcLinkClient(
        stateStore: _InMemoryPairingStateStore(),
        protocolCodec: codec,
        appVersion: '0.1.0+1',
      );
      addTearDown(client.dispose);

      expect(
        () => client.submitPairRequest(
          server.qrPayload(
            tlsPin: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
          ),
        ),
        throwsA(
          isA<PairingTransportException>().having(
            (error) => error.issue,
            'issue',
            PairingTransportIssue.tlsPinMismatch,
          ),
        ),
      );
    });

    test('maps remote token errors onto the failures stream', () async {
      final server = await _SecureWebSocketHarness.start(
        onMessage: (socket, rawMessage) {
          if (rawMessage['type'] != 'pair_request') {
            return;
          }
          socket.add(
            jsonEncode(<String, Object?>{
              'v': 1,
              'type': 'error',
              'id': 'b4f18f8d-1eeb-4fe4-a0d3-7dfce3f41ec7',
              'ts': DateTime.utc(2026, 4, 4, 12).millisecondsSinceEpoch,
              'device_id': 'c26fe4a9-c426-4f6f-8d4e-94f55979e7e1',
              'payload': <String, Object?>{
                'code': ProtocolErrorCode.pairTokenInvalid.value,
                'message': 'token rejected',
                'retryable': false,
              },
              'sig': '',
            }),
          );
        },
      );
      addTearDown(server.close);
      final client = PcLinkClient(
        stateStore: _InMemoryPairingStateStore(),
        protocolCodec: codec,
        appVersion: '0.1.0+1',
      );
      addTearDown(client.dispose);

      await client.submitPairRequest(server.qrPayload());
      final failure = await client.failures.first;

      expect(failure.issue, PairingTransportIssue.tokenRejected);
      expect(failure.remoteCode, ProtocolErrorCode.pairTokenInvalid);
    });

    test(
      'projects protocol version mismatch into a compatibility pairing failure',
      () async {
        final server = await _SecureWebSocketHarness.start(
          onMessage: (socket, rawMessage) {
            if (rawMessage['type'] != 'pair_request') {
              return;
            }
            socket.add(
              jsonEncode(<String, Object?>{
                'v': 1,
                'type': 'error',
                'id': 'c4f18f8d-1eeb-4fe4-a0d3-7dfce3f41ec8',
                'ts': DateTime.utc(2026, 4, 4, 12).millisecondsSinceEpoch,
                'device_id': 'c26fe4a9-c426-4f6f-8d4e-94f55979e7e1',
                'payload': <String, Object?>{
                  'code': ProtocolErrorCode.protocolVersionUnsupported.value,
                  'message': 'desktop only supports bridge protocol v2',
                  'retryable': false,
                },
                'sig': '',
              }),
            );
          },
        );
        addTearDown(server.close);
        final client = PcLinkClient(
          stateStore: _InMemoryPairingStateStore(),
          protocolCodec: codec,
          appVersion: '0.1.0+1',
        );
        addTearDown(client.dispose);

        await client.submitPairRequest(server.qrPayload());
        final failure = await client.failures.first;

        expect(failure.issue, PairingTransportIssue.protocolRejected);
        expect(
          failure.remoteCode,
          ProtocolErrorCode.protocolVersionUnsupported,
        );
        expect(
          failure.details,
          contains('not on compatible Typefree builds yet'),
        );
        expect(failure.details, isNot(contains('bridge protocol v2')));
      },
    );

    test(
      'persists trust then auto-opens hello and bridge probe after pair_accept',
      () async {
        final store = _InMemoryPairingStateStore();
        final server = await _SecureWebSocketHarness.start(
          onMessage: (socket, rawMessage) {
            switch (rawMessage['type']) {
              case 'pair_request':
                socket.add(_pairAcceptJson());
                return;
              case 'hello':
                socket.add(
                  _helloAckJson(sessionId: rawMessage['session_id'] as String),
                );
                return;
              case 'insert_text':
                socket.add(
                  _ackJson(
                    sessionId: rawMessage['session_id'] as String,
                    ackId: rawMessage['id'] as String,
                    ackSeq: rawMessage['seq'] as int,
                  ),
                );
                return;
            }
          },
        );
        addTearDown(server.close);
        final client = PcLinkClient(
          stateStore: store,
          protocolCodec: codec,
          appVersion: '0.1.0+1',
        );
        addTearDown(client.dispose);

        await client.submitPairRequest(server.qrPayload());
        final approval = await client.approvals.first;
        final connected = await client.connectionStates.firstWhere(
          (state) => state.status == BridgeConnectionStatus.connected,
        );

        expect(approval.pairingId, 'f2d76426-86a8-40f5-b1d2-73e971b6b714');
        expect(store.trustedDesktop?.pairingId, approval.pairingId);
        expect(connected.sessionId, isNotNull);
        expect(connected.lastAckSeq, 2);
      },
    );

    test(
      'does not emit a pairing failure when the desktop closes after pair_accept',
      () async {
        final store = _InMemoryPairingStateStore();
        final observedFailures = <PairingTransportException>[];
        final server = await _SecureWebSocketHarness.start(
          onMessage: (socket, rawMessage) async {
            switch (rawMessage['type']) {
              case 'pair_request':
                socket.add(_pairAcceptJson());
                await Future<void>.delayed(const Duration(milliseconds: 10));
                await socket.close();
                return;
              case 'hello':
                socket.add(
                  _helloAckJson(sessionId: rawMessage['session_id'] as String),
                );
                return;
              case 'insert_text':
                socket.add(
                  _ackJson(
                    sessionId: rawMessage['session_id'] as String,
                    ackId: rawMessage['id'] as String,
                    ackSeq: rawMessage['seq'] as int,
                  ),
                );
                return;
            }
          },
        );
        addTearDown(server.close);
        final client = PcLinkClient(
          stateStore: store,
          protocolCodec: codec,
          appVersion: '0.1.0+1',
        );
        addTearDown(client.dispose);
        final failureSubscription = client.failures.listen(
          observedFailures.add,
        );
        addTearDown(failureSubscription.cancel);

        await client.submitPairRequest(server.qrPayload());
        final approval = await client.approvals.first;
        final connected = await client.connectionStates.firstWhere(
          (state) => state.status == BridgeConnectionStatus.connected,
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(approval.pairingId, 'f2d76426-86a8-40f5-b1d2-73e971b6b714');
        expect(connected.status, BridgeConnectionStatus.connected);
        expect(
          observedFailures
              .where(
                (error) =>
                    error.issue == PairingTransportIssue.connectionClosed,
              )
              .toList(),
          isEmpty,
        );
      },
    );

    test('restoreTrustedSession reuses the saved desktop binding', () async {
      final store = _InMemoryPairingStateStore(
        trustedDesktop: const TrustedDesktopBinding(
          pairingId: 'f2d76426-86a8-40f5-b1d2-73e971b6b714',
          pcId: '9f74d4f8-4a27-4d7d-b535-dc9876dd8c37',
          pcName: 'Desktop Harness',
          endpoint: 'wss://127.0.0.1:1/ws',
          tlsSpkiSha256: _SecureWebSocketHarness.tlsPin,
          pcPubkey: 'cGNfcHVia2V5',
          maxTextChars: 4000,
          lastAckSeq: 3,
        ),
      );
      final server = await _SecureWebSocketHarness.start(
        onMessage: (socket, rawMessage) {
          switch (rawMessage['type']) {
            case 'hello':
              socket.add(
                _helloAckJson(sessionId: rawMessage['session_id'] as String),
              );
              return;
            case 'insert_text':
              socket.add(
                _ackJson(
                  sessionId: rawMessage['session_id'] as String,
                  ackId: rawMessage['id'] as String,
                  ackSeq: rawMessage['seq'] as int,
                ),
              );
              return;
          }
        },
      );
      addTearDown(server.close);
      store.trustedDesktop = store.trustedDesktop!.copyWith(
        endpoint: 'wss://127.0.0.1:${server.server.port}/ws',
      );
      final client = PcLinkClient(
        stateStore: store,
        protocolCodec: codec,
        appVersion: '0.1.0+1',
      );
      addTearDown(client.dispose);

      await client.restoreTrustedSession();
      final connected = await client.connectionStates.firstWhere(
        (state) => state.status == BridgeConnectionStatus.connected,
      );

      expect(connected.pcName, 'Desktop Harness');
      expect(connected.compatibilityIssue, isNull);
      expect(connected.recoveryAction, isNull);
      expect(connected.lastAckSeq, 2);
      expect(store.trustedDesktop?.lastAckSeq, 2);
    });

    test(
      'projects trusted reconnect compatibility failures onto bridge state',
      () async {
        final store = _InMemoryPairingStateStore(
          trustedDesktop: const TrustedDesktopBinding(
            pairingId: 'f2d76426-86a8-40f5-b1d2-73e971b6b714',
            pcId: '9f74d4f8-4a27-4d7d-b535-dc9876dd8c37',
            pcName: 'Desktop Harness',
            endpoint: 'wss://127.0.0.1:1/ws',
            tlsSpkiSha256: _SecureWebSocketHarness.tlsPin,
            pcPubkey: 'cGNfcHVia2V5',
            maxTextChars: 4000,
            lastAckSeq: 3,
          ),
        );
        final server = await _SecureWebSocketHarness.start(
          onMessage: (socket, rawMessage) {
            if (rawMessage['type'] != 'hello') {
              return;
            }
            socket.add(
              _sessionErrorJson(
                sessionId: rawMessage['session_id'] as String,
                seq: 1,
                code: ProtocolErrorCode.capabilityNotSupported,
                message: 'missing secure_reconnect capability',
                retryable: false,
              ),
            );
          },
        );
        addTearDown(server.close);
        store.trustedDesktop = store.trustedDesktop!.copyWith(
          endpoint: 'wss://127.0.0.1:${server.server.port}/ws',
        );
        final client = PcLinkClient(
          stateStore: store,
          protocolCodec: codec,
          appVersion: '0.1.0+1',
        );
        addTearDown(client.dispose);

        await client.restoreTrustedSession();
        final failed = await client.connectionStates.firstWhere(
          (state) => state.status == BridgeConnectionStatus.failed,
        );

        expect(
          failed.compatibilityIssue,
          PairingCompatibilityIssue.capabilityNotSupported,
        );
        expect(failed.remoteCode, ProtocolErrorCode.capabilityNotSupported);
        expect(
          failed.note,
          contains(
            'does not support the secure bridge feature this phone expects',
          ),
        );
        expect(
          failed.recoveryAction,
          contains('Update the desktop app to a compatible build'),
        );
        expect(failed.note, isNot(contains('secure_reconnect')));
      },
    );

    test(
      'rejects hello_ack messages that are not on the current protocol version',
      () async {
        final store = _InMemoryPairingStateStore(
          trustedDesktop: const TrustedDesktopBinding(
            pairingId: 'f2d76426-86a8-40f5-b1d2-73e971b6b714',
            pcId: '9f74d4f8-4a27-4d7d-b535-dc9876dd8c37',
            pcName: 'Desktop Harness',
            endpoint: 'wss://127.0.0.1:1/ws',
            tlsSpkiSha256: _SecureWebSocketHarness.tlsPin,
            pcPubkey: 'cGNfcHVia2V5',
            maxTextChars: 4000,
            lastAckSeq: 3,
          ),
        );
        final server = await _SecureWebSocketHarness.start(
          onMessage: (socket, rawMessage) {
            if (rawMessage['type'] != 'hello') {
              return;
            }
            socket.add(
              _helloAckJson(
                sessionId: rawMessage['session_id'] as String,
                version: 2,
              ),
            );
          },
        );
        addTearDown(server.close);
        store.trustedDesktop = store.trustedDesktop!.copyWith(
          endpoint: 'wss://127.0.0.1:${server.server.port}/ws',
        );
        final client = PcLinkClient(
          stateStore: store,
          protocolCodec: codec,
          appVersion: '0.1.0+1',
        );
        addTearDown(client.dispose);

        await client.restoreTrustedSession();
        final failed = await client.connectionStates.firstWhere(
          (state) => state.status == BridgeConnectionStatus.failed,
        );

        expect(
          failed.compatibilityIssue,
          PairingCompatibilityIssue.protocolVersionUnsupported,
        );
        expect(failed.remoteCode, ProtocolErrorCode.protocolVersionUnsupported);
        expect(failed.note, contains('not on compatible Typefree builds yet'));
      },
    );

    test(
      'sends confirmed final text over the trusted session and waits for ack',
      () async {
        final store = _InMemoryPairingStateStore();
        final server = await _SecureWebSocketHarness.start(
          onMessage: (socket, rawMessage) {
            switch (rawMessage['type']) {
              case 'pair_request':
                socket.add(_pairAcceptJson());
                return;
              case 'hello':
                socket.add(
                  _helloAckJson(sessionId: rawMessage['session_id'] as String),
                );
                return;
              case 'insert_text':
                final payload = rawMessage['payload'] as Map<String, Object?>;
                socket.add(
                  _ackJson(
                    sessionId: rawMessage['session_id'] as String,
                    ackId: rawMessage['id'] as String,
                    ackSeq: rawMessage['seq'] as int,
                  ),
                );
                expect(payload['target'], 'focused');
                return;
            }
          },
        );
        addTearDown(server.close);
        final client = PcLinkClient(
          stateStore: store,
          protocolCodec: codec,
          appVersion: '0.1.0+1',
        );
        addTearDown(client.dispose);

        await client.submitPairRequest(server.qrPayload());
        await client.connectionStates.firstWhere(
          (state) => state.status == BridgeConnectionStatus.connected,
        );

        final result = await client.sendConfirmedText(
          'Ship typed delivery seams first.',
        );

        expect(result.issue, BridgeSendIssue.accepted);
        expect(result.ackSeq, 4);
        expect(
          result.message,
          contains(
            'cannot tell whether Windows used direct delivery or clipboard fallback',
          ),
        );
        expect(store.trustedDesktop?.lastAckSeq, 4);
      },
    );

    test(
      'maps request-level desktop errors onto a rejected send result',
      () async {
        final store = _InMemoryPairingStateStore();
        final server = await _SecureWebSocketHarness.start(
          onMessage: (socket, rawMessage) {
            switch (rawMessage['type']) {
              case 'pair_request':
                socket.add(_pairAcceptJson());
                return;
              case 'hello':
                socket.add(
                  _helloAckJson(sessionId: rawMessage['session_id'] as String),
                );
                return;
              case 'insert_text':
                final payload = rawMessage['payload'] as Map<String, Object?>;
                final text = payload['text'] as String;
                if (text == PcLinkClient.bridgeProbeText) {
                  socket.add(
                    _ackJson(
                      sessionId: rawMessage['session_id'] as String,
                      ackId: rawMessage['id'] as String,
                      ackSeq: rawMessage['seq'] as int,
                    ),
                  );
                  return;
                }
                socket.add(
                  _sessionErrorJson(
                    sessionId: rawMessage['session_id'] as String,
                    seq: 5,
                    code: ProtocolErrorCode.inputInjectionFailed,
                    message: 'Desktop rejected the current target.',
                    retryable: false,
                  ),
                );
                return;
            }
          },
        );
        addTearDown(server.close);
        final client = PcLinkClient(
          stateStore: store,
          protocolCodec: codec,
          appVersion: '0.1.0+1',
        );
        addTearDown(client.dispose);

        await client.submitPairRequest(server.qrPayload());
        await client.connectionStates.firstWhere(
          (state) => state.status == BridgeConnectionStatus.connected,
        );

        final result = await client.sendConfirmedText(
          'Current target rejects direct insertion.',
        );

        expect(result.issue, BridgeSendIssue.rejected);
        expect(result.remoteCode, ProtocolErrorCode.inputInjectionFailed);
        expect(
          result.message,
          contains('rejected delivery for the current target'),
        );
        expect(
          client.currentConnectionState.status,
          BridgeConnectionStatus.connected,
        );
        expect(store.trustedDesktop?.lastAckSeq, 4);
      },
    );

    test(
      'retries the same session frame once before declaring send timeout',
      () async {
        final store = _InMemoryPairingStateStore();
        var deliveryAttemptCount = 0;
        final server = await _SecureWebSocketHarness.start(
          onMessage: (socket, rawMessage) {
            switch (rawMessage['type']) {
              case 'pair_request':
                socket.add(_pairAcceptJson());
                return;
              case 'hello':
                socket.add(
                  _helloAckJson(sessionId: rawMessage['session_id'] as String),
                );
                return;
              case 'insert_text':
                final payload = rawMessage['payload'] as Map<String, Object?>;
                final text = payload['text'] as String;
                if (text == PcLinkClient.bridgeProbeText) {
                  socket.add(
                    _ackJson(
                      sessionId: rawMessage['session_id'] as String,
                      ackId: rawMessage['id'] as String,
                      ackSeq: rawMessage['seq'] as int,
                    ),
                  );
                  return;
                }
                deliveryAttemptCount += 1;
                if (deliveryAttemptCount >= 2) {
                  socket.add(
                    _ackJson(
                      sessionId: rawMessage['session_id'] as String,
                      ackId: rawMessage['id'] as String,
                      ackSeq: rawMessage['seq'] as int,
                    ),
                  );
                }
                return;
            }
          },
        );
        addTearDown(server.close);
        final client = PcLinkClient(
          stateStore: store,
          protocolCodec: codec,
          appVersion: '0.1.0+1',
          sendAckTimeout: const Duration(milliseconds: 20),
        );
        addTearDown(client.dispose);

        await client.submitPairRequest(server.qrPayload());
        await client.connectionStates.firstWhere(
          (state) => state.status == BridgeConnectionStatus.connected,
        );

        final result = await client.sendConfirmedText(
          'Ack timeout should retry the same session frame once.',
        );

        expect(result.issue, BridgeSendIssue.accepted);
        expect(result.attempts, 2);
        expect(deliveryAttemptCount, 2);
      },
    );
  });

  test(
    'TlsPinVerifier derives the expected SPKI pin from the fixture cert',
    () {
      final verifier = const TlsPinVerifier();
      final pem = File('test/fixtures/tls/desktop-cert.pem').readAsStringSync();

      expect(
        verifier.pinFromPem(pem),
        '2KOMwBQhu3CQ6-jHUq132HJIpQHsbcPUfcEYTpfmpzU',
      );
    },
  );
}

class _InMemoryPairingStateStore implements PairingStateStore {
  _InMemoryPairingStateStore({this.trustedDesktop});

  TrustedDesktopBinding? trustedDesktop;

  @override
  Future<void> clearTrustedDesktop() async {
    trustedDesktop = null;
  }

  @override
  Future<MobilePairingIdentity> loadOrCreateIdentity() async {
    return const MobilePairingIdentity(
      deviceId: 'c26fe4a9-c426-4f6f-8d4e-94f55979e7e1',
      phoneName: 'Android-LAB',
      phonePublicKey: 'dGVzdC1wdWJrZXk',
    );
  }

  @override
  Future<TrustedDesktopBinding?> loadTrustedDesktop() async {
    return trustedDesktop;
  }

  @override
  Future<void> saveTrustedDesktop(TrustedDesktopBinding binding) async {
    trustedDesktop = binding;
  }
}

typedef _MessageHook =
    FutureOr<void> Function(WebSocket socket, Map<String, Object?> rawMessage);

class _SecureWebSocketHarness {
  _SecureWebSocketHarness._({
    required this.server,
    required this.messages,
    required this.onMessage,
  });

  static const String tlsPin = '2KOMwBQhu3CQ6-jHUq132HJIpQHsbcPUfcEYTpfmpzU';

  final HttpServer server;
  final StreamController<Map<String, Object?>> messages;
  final _MessageHook? onMessage;

  static Future<_SecureWebSocketHarness> start({
    _MessageHook? onMessage,
  }) async {
    final context = SecurityContext()
      ..useCertificateChain('test/fixtures/tls/desktop-cert.pem')
      ..usePrivateKey('test/fixtures/tls/desktop-key.pem');
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    final messages = StreamController<Map<String, Object?>>.broadcast();
    final harness = _SecureWebSocketHarness._(
      server: server,
      messages: messages,
      onMessage: onMessage,
    );

    server.listen((request) async {
      if (request.uri.path != '/ws') {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }

      final socket = await WebSocketTransformer.upgrade(request);
      socket.listen((dynamic data) async {
        if (data is! String) {
          return;
        }
        final decoded = jsonDecode(data) as Map<String, Object?>;
        messages.add(decoded);
        if (harness.onMessage != null) {
          await harness.onMessage!(socket, decoded);
        }
      });
    });

    return harness;
  }

  Future<void> close() async {
    await server.close(force: true);
    await messages.close();
  }

  Future<Map<String, Object?>> nextClientMessage() => messages.stream.first;

  PairingQrPayload qrPayload({String tlsPin = _SecureWebSocketHarness.tlsPin}) {
    return PairingQrPayload(
      version: 1,
      pcId: '9f74d4f8-4a27-4d7d-b535-dc9876dd8c37',
      pcName: 'Desktop Harness',
      endpoint: 'wss://127.0.0.1:${server.port}/ws',
      tlsSpkiSha256: tlsPin,
      pairToken: 'pairing-token-voiceinputbridge',
      expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 5)),
      capabilities: const <PairingCapability>[PairingCapability.insertText],
      challenge: 'desktop-challenge-value',
    );
  }
}

String _pairAcceptJson() {
  return jsonEncode(<String, Object?>{
    'v': 1,
    'type': 'pair_accept',
    'id': '2ae1a789-e6db-4c57-8ca9-557b61fd64e4',
    'ts': DateTime.utc(2026, 4, 4, 12).millisecondsSinceEpoch,
    'device_id': 'c26fe4a9-c426-4f6f-8d4e-94f55979e7e1',
    'payload': <String, Object?>{
      'pairing_id': 'f2d76426-86a8-40f5-b1d2-73e971b6b714',
      'pc_pubkey': 'cGNfcHVia2V5',
      'server_time': DateTime.utc(2026, 4, 4, 12).millisecondsSinceEpoch,
      'policy': <String, Object?>{'max_text_chars': 4000},
    },
    'sig': '',
  });
}

String _helloAckJson({
  required String sessionId,
  int version = 1,
  List<String> serverCaps = const <String>['insert_text'],
}) {
  return jsonEncode(<String, Object?>{
    'v': version,
    'type': 'hello_ack',
    'id': 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
    'ts': DateTime.utc(2026, 4, 4, 12, 0, 1).millisecondsSinceEpoch,
    'session_id': sessionId,
    'seq': 1,
    'device_id': '9f74d4f8-4a27-4d7d-b535-dc9876dd8c37',
    'payload': <String, Object?>{
      'session_id': sessionId,
      'server_caps': serverCaps,
      'seq_start': 1,
    },
    'sig': '',
  });
}

String _ackJson({
  required String sessionId,
  required String ackId,
  required int ackSeq,
}) {
  return jsonEncode(<String, Object?>{
    'v': 1,
    'type': 'ack',
    'id': '77777777-7777-4777-8777-777777777777',
    'ts': DateTime.utc(2026, 4, 4, 12, 0, 2).millisecondsSinceEpoch,
    'session_id': sessionId,
    'seq': 3,
    'device_id': '9f74d4f8-4a27-4d7d-b535-dc9876dd8c37',
    'payload': <String, Object?>{'ack_seq': ackSeq, 'ack_id': ackId},
    'sig': '',
  });
}

String _sessionErrorJson({
  required String sessionId,
  required int seq,
  required ProtocolErrorCode code,
  required String message,
  required bool retryable,
}) {
  return jsonEncode(<String, Object?>{
    'v': 1,
    'type': 'error',
    'id': '99999999-9999-4999-8999-999999999999',
    'ts': DateTime.utc(2026, 4, 4, 12, 0, 3).millisecondsSinceEpoch,
    'session_id': sessionId,
    'seq': seq,
    'device_id': '9f74d4f8-4a27-4d7d-b535-dc9876dd8c37',
    'payload': <String, Object?>{
      'code': code.value,
      'message': message,
      'retryable': retryable,
    },
    'sig': '',
  });
}
