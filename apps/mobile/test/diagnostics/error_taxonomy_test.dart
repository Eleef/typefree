import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/diagnostics/error_taxonomy.dart';
import 'package:mobile/core/protocol/error_codes.dart';
import 'package:mobile/core/services/pc_link_client.dart';
import 'package:mobile/core/services/speech_engine.dart';

void main() {
  test('maps every protocol error code into the shared taxonomy', () {
    for (final code in ProtocolErrorCode.values) {
      final family = familyForProtocolError(code);
      expect(DiagnosticFamily.values, contains(family));
    }
  });

  test('keeps protocol mappings aligned with desktop groupings', () {
    expect(
      familyForProtocolError(ProtocolErrorCode.authTlsPinMismatch),
      DiagnosticFamily.authentication,
    );
    expect(
      familyForProtocolError(ProtocolErrorCode.protocolSeqMismatch),
      DiagnosticFamily.authentication,
    );
    expect(
      familyForProtocolError(ProtocolErrorCode.capabilityNotSupported),
      DiagnosticFamily.capabilityBoundary,
    );
    expect(
      familyForProtocolError(ProtocolErrorCode.inputInjectionFailed),
      DiagnosticFamily.delivery,
    );
    expect(
      familyForProtocolError(ProtocolErrorCode.serverInternal),
      DiagnosticFamily.internalError,
    );
  });

  test(
    'maps pairing transport issues into connection/authentication families',
    () {
      const pinMismatch = PairingTransportException(
        PairingTransportIssue.tlsPinMismatch,
        'pin mismatch',
        remoteCode: ProtocolErrorCode.authTlsPinMismatch,
      );
      const connectionClosed = PairingTransportException(
        PairingTransportIssue.connectionClosed,
        'closed',
      );
      const rejected = PairingTransportException(
        PairingTransportIssue.protocolRejected,
        'unsupported capability',
        remoteCode: ProtocolErrorCode.capabilityNotSupported,
      );

      expect(pinMismatch.diagnosticFamily, DiagnosticFamily.authentication);
      expect(connectionClosed.diagnosticFamily, DiagnosticFamily.connection);
      expect(rejected.diagnosticFamily, DiagnosticFamily.capabilityBoundary);
    },
  );

  test(
    'maps bridge send results into connection and protocol-derived families',
    () {
      const accepted = BridgeSendResult(
        issue: BridgeSendIssue.accepted,
        requestId: '11111111-1111-4111-8111-111111111111',
        message: 'ok',
        attempts: 1,
        retryable: false,
      );
      const timedOut = BridgeSendResult(
        issue: BridgeSendIssue.timedOut,
        requestId: '22222222-2222-4222-8222-222222222222',
        message: 'timeout',
        attempts: 1,
        retryable: false,
      );
      const rejected = BridgeSendResult(
        issue: BridgeSendIssue.rejected,
        requestId: '33333333-3333-4333-8333-333333333333',
        message: 'too large',
        attempts: 1,
        retryable: false,
        remoteCode: ProtocolErrorCode.textTooLarge,
      );

      expect(accepted.diagnosticFamily, isNull);
      expect(timedOut.diagnosticFamily, DiagnosticFamily.connection);
      expect(rejected.diagnosticFamily, DiagnosticFamily.capabilityBoundary);
    },
  );

  test('maps speech bridge and recognizer codes into stable families', () {
    const permissionDenied = SpeechEngineException(
      code: 'permission_denied',
      message: 'missing',
    );
    const recognizerRuntime = SpeechEngineException(
      code: 'recognizer_runtime_failure',
      message: 'runtime',
    );
    const contractInvalid = SpeechEngineException(
      code: 'bridge_contract_invalid',
      message: 'contract',
    );
    const recognizerEvent = SpeechEngineEvent(
      type: SpeechEngineEventType.recognizerError,
      note: 'network',
      errorCode: 'network_timeout',
    );
    const timeoutEvent = SpeechEngineEvent(
      type: SpeechEngineEventType.recognizerError,
      note: 'timeout',
      errorCode: 'finalization_timeout',
    );

    expect(
      permissionDenied.diagnosticFamily,
      DiagnosticFamily.capabilityBoundary,
    );
    expect(recognizerRuntime.diagnosticFamily, DiagnosticFamily.recognition);
    expect(contractInvalid.diagnosticFamily, DiagnosticFamily.internalError);
    expect(recognizerEvent.diagnosticFamily, DiagnosticFamily.connection);
    expect(timeoutEvent.diagnosticFamily, DiagnosticFamily.recognition);
    expect(
      familyForRecognizerErrorCode('network'),
      DiagnosticFamily.connection,
    );
    expect(
      familyForRecognizerErrorCode('network_timeout'),
      DiagnosticFamily.connection,
    );
    expect(
      familyForRecognizerErrorCode('busy'),
      DiagnosticFamily.internalError,
    );
  });
}
