import 'package:mobile/core/protocol/codec.dart';
import 'package:mobile/core/services/pc_link_client.dart';
import 'package:mobile/features/speech_input/speech_session_controller.dart';
import 'package:mobile/features/speech_input/speech_session_state.dart';

class MobileAutomationController {
  MobileAutomationController({
    required PairingProtocolCodec protocolCodec,
    required PairingClient pairingClient,
    SpeechSessionController? speechSessionController,
  }) : _protocolCodec = protocolCodec,
       _pairingClient = pairingClient,
       _speechSessionController = speechSessionController;

  final PairingProtocolCodec _protocolCodec;
  final PairingClient _pairingClient;
  final SpeechSessionController? _speechSessionController;

  Future<PairingSubmissionReceipt> submitQrPayloadJson(String rawValue) async {
    final payload = _protocolCodec.parseQrPayload(rawValue);
    return _pairingClient.submitPairRequest(payload);
  }

  Future<void> clearPendingPairing() {
    return _pairingClient.clearPendingPairing();
  }

  Future<void> restoreTrustedSession() {
    return _pairingClient.restoreTrustedSession();
  }

  Future<BridgeSendResult> sendText(String text) {
    return _pairingClient.sendConfirmedText(text);
  }

  BridgeConnectionState get connectionState =>
      _pairingClient.currentConnectionState;

  SpeechSessionController? get speechSessionController =>
      _speechSessionController;

  Map<String, Object?> snapshotSpeechState() {
    final controller = _speechSessionController;
    if (controller == null) {
      return <String, Object?>{
        'status': 'unavailable',
        'note': 'Speech automation controller is not wired for this build.',
      };
    }
    final state = controller.state;
    return <String, Object?>{
      'status': state.status.name,
      'status_label': state.statusLabel,
      'text_source': state.textSource.name,
      'candidate': state.candidateTranscript,
      'confirmed_candidate': state.confirmedCandidateTranscript,
      'final_transcript': state.finalTranscript,
      'ready_to_send': state.status == SpeechSessionStatus.readyToSend,
      'send_stage': state.sendStage.name,
      'send_message': state.sendMessage,
      'send_attempts': state.sendAttempts,
      'bridge_ready': state.bridgeReady,
      'has_trusted_desktop': state.hasTrustedDesktop,
      'confirmation_stage': state.confirmationStage.name,
      'is_candidate_confirmed': state.isCandidateConfirmed,
    };
  }

  Future<void> simulateFinalTranscript(String text) async {
    final controller = _speechSessionController;
    if (controller == null) {
      throw StateError(
        'Speech automation controller is not wired for this build.',
      );
    }
    controller.simulateFinalTranscript(text);
  }

  Future<BridgeSendResult> confirmAndSendCandidate() async {
    final controller = _speechSessionController;
    if (controller == null) {
      throw StateError(
        'Speech automation controller is not wired for this build.',
      );
    }
    return controller.confirmAndSendForAutomation();
  }
}
