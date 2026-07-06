import 'package:mobile/core/protocol/error_codes.dart';
import 'package:mobile/core/services/pc_link_client.dart';
import 'package:mobile/core/services/speech_engine.dart';

enum DiagnosticFamily {
  recognition,
  connection,
  authentication,
  delivery,
  capabilityBoundary,
  internalError;

  String get wireValue => switch (this) {
    DiagnosticFamily.recognition => 'recognition',
    DiagnosticFamily.connection => 'connection',
    DiagnosticFamily.authentication => 'authentication',
    DiagnosticFamily.delivery => 'delivery',
    DiagnosticFamily.capabilityBoundary => 'capability_boundary',
    DiagnosticFamily.internalError => 'internal_error',
  };
}

DiagnosticFamily familyForProtocolError(ProtocolErrorCode code) {
  return switch (code) {
    ProtocolErrorCode.authTlsPinMismatch ||
    ProtocolErrorCode.authPairingNotFound ||
    ProtocolErrorCode.authDeviceRevoked ||
    ProtocolErrorCode.authSignatureInvalid ||
    ProtocolErrorCode.authSignatureRequired ||
    ProtocolErrorCode.pairTokenExpired ||
    ProtocolErrorCode.pairTokenInvalid ||
    ProtocolErrorCode.pairUserRejected ||
    ProtocolErrorCode.protocolInvalidMessage ||
    ProtocolErrorCode.protocolSeqMismatch ||
    ProtocolErrorCode.protocolTimestampSkew => DiagnosticFamily.authentication,
    ProtocolErrorCode.protocolVersionUnsupported ||
    ProtocolErrorCode.capabilityNotSupported ||
    ProtocolErrorCode.textTooLarge => DiagnosticFamily.capabilityBoundary,
    ProtocolErrorCode.inputInjectionFailed => DiagnosticFamily.delivery,
    ProtocolErrorCode.serverInternal => DiagnosticFamily.internalError,
  };
}

DiagnosticFamily familyForPairingTransportIssue(
  PairingTransportIssue issue, {
  ProtocolErrorCode? remoteCode,
}) {
  return switch (issue) {
    PairingTransportIssue.connectionFailed ||
    PairingTransportIssue.sendFailed ||
    PairingTransportIssue.connectionClosed => DiagnosticFamily.connection,
    PairingTransportIssue.tlsPinMismatch ||
    PairingTransportIssue.tokenRejected => DiagnosticFamily.authentication,
    PairingTransportIssue.protocolRejected =>
      remoteCode == null
          ? DiagnosticFamily.internalError
          : familyForProtocolError(remoteCode),
  };
}

DiagnosticFamily? familyForBridgeSendResult(BridgeSendResult result) {
  return switch (result.issue) {
    BridgeSendIssue.accepted => null,
    BridgeSendIssue.connectionFailed ||
    BridgeSendIssue.timedOut => DiagnosticFamily.connection,
    BridgeSendIssue.rejected =>
      result.remoteCode == null
          ? DiagnosticFamily.internalError
          : familyForProtocolError(result.remoteCode!),
  };
}

DiagnosticFamily familyForSpeechEngineExceptionCode(String code) {
  return switch (code) {
    'permission_denied' ||
    'permanently_denied' ||
    'recognizer_unavailable' ||
    'foreground_required' ||
    'settings_unavailable' => DiagnosticFamily.capabilityBoundary,
    'recognizer_runtime_failure' ||
    'audio' ||
    'network' ||
    'network_timeout' ||
    'no_match' ||
    'server' ||
    'speech_timeout' ||
    'finalization_timeout' => DiagnosticFamily.recognition,
    'client' ||
    'busy' ||
    'already_listening' ||
    'bridge_contract_invalid' ||
    'event_contract_invalid' ||
    'start_contract_invalid' ||
    'bridge_runtime_failure' ||
    'channel_disposed' ||
    'permission_request_in_progress' => DiagnosticFamily.internalError,
    _ => DiagnosticFamily.internalError,
  };
}

DiagnosticFamily familyForRecognizerErrorCode(String? code) {
  if (code == null || code.isEmpty) {
    return DiagnosticFamily.internalError;
  }
  return switch (code) {
    'audio' => DiagnosticFamily.recognition,
    'client' => DiagnosticFamily.internalError,
    'permission' => DiagnosticFamily.capabilityBoundary,
    'network' || 'network_timeout' => DiagnosticFamily.connection,
    'no_match' => DiagnosticFamily.recognition,
    'busy' => DiagnosticFamily.internalError,
    'server' => DiagnosticFamily.recognition,
    'speech_timeout' || 'finalization_timeout' => DiagnosticFamily.recognition,
    _ => DiagnosticFamily.internalError,
  };
}

extension PairingTransportExceptionDiagnostics on PairingTransportException {
  DiagnosticFamily get diagnosticFamily =>
      familyForPairingTransportIssue(issue, remoteCode: remoteCode);
}

extension BridgeSendResultDiagnostics on BridgeSendResult {
  DiagnosticFamily? get diagnosticFamily => familyForBridgeSendResult(this);
}

extension SpeechEngineExceptionDiagnostics on SpeechEngineException {
  DiagnosticFamily get diagnosticFamily =>
      familyForSpeechEngineExceptionCode(code);
}

extension SpeechEngineEventDiagnostics on SpeechEngineEvent {
  DiagnosticFamily? get diagnosticFamily {
    if (type != SpeechEngineEventType.recognizerError) {
      return null;
    }
    return familyForRecognizerErrorCode(errorCode);
  }
}
