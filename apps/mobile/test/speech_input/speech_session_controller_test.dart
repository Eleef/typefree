import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/protocol/error_codes.dart';
import 'package:mobile/core/protocol/message_models.dart';
import 'package:mobile/core/services/pc_link_client.dart';
import 'package:mobile/core/services/speech_engine.dart';
import 'package:mobile/features/speech_input/speech_session_controller.dart';
import 'package:mobile/features/speech_input/speech_session_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'speech_review_before_send': true,
    });
  });

  test(
    'projects permission-required state when microphone access is denied',
    () async {
      final controller = SpeechSessionController(
        speechEngine: _FakeSpeechEngine(
          availability: const SpeechAvailability(
            permissionStatus: SpeechPermissionStatus.denied,
            recognizerAvailable: true,
            supportsOnDevice: true,
            selectedMode: SpeechRecognizerMode.onDevice,
            note: 'Microphone permission is still required.',
          ),
        ),
      );

      await _flushAsyncWork();

      expect(controller.state.status, SpeechSessionStatus.permissionRequired);
      expect(controller.state.primaryActionLabel, '授权麦克风');
      expect(controller.state.permissionStatus, SpeechPermissionStatus.denied);

      controller.dispose();
    },
  );

  test(
    'moves into listening state and keeps partial preview separate from final text',
    () async {
      final engine = _FakeSpeechEngine(
        availability: const SpeechAvailability(
          permissionStatus: SpeechPermissionStatus.granted,
          recognizerAvailable: true,
          supportsOnDevice: false,
          selectedMode: SpeechRecognizerMode.networkBacked,
          note: 'The device will use the system recognizer.',
        ),
        startReceipt: const SpeechStartReceipt(
          modeUsed: SpeechRecognizerMode.networkBacked,
          note: 'Speech recognition started with the system recognizer.',
        ),
      );
      final controller = SpeechSessionController(speechEngine: engine);

      await _flushAsyncWork();
      await controller.startVoiceInput();
      engine.emitEvent(
        const SpeechEngineEvent(
          type: SpeechEngineEventType.partialResult,
          note: 'Partial preview updated.',
          transcriptText: 'hello wor',
        ),
      );
      await _flushAsyncWork();

      expect(controller.state.status, SpeechSessionStatus.listening);
      expect(controller.state.partialTranscript, 'hello wor');
      expect(controller.state.finalTranscript, isEmpty);
      expect(controller.state.selectedMode, SpeechRecognizerMode.networkBacked);

      controller.dispose();
    },
  );

  test(
    'transitions through finalizing into local review state when final transcript arrives',
    () async {
      final engine = _FakeSpeechEngine(
        availability: const SpeechAvailability(
          permissionStatus: SpeechPermissionStatus.granted,
          recognizerAvailable: true,
          supportsOnDevice: true,
          selectedMode: SpeechRecognizerMode.onDevice,
          note: 'The device will use the on-device recognizer.',
        ),
        startReceipt: const SpeechStartReceipt(
          modeUsed: SpeechRecognizerMode.onDevice,
          note: 'Speech recognition started.',
        ),
      );
      final controller = SpeechSessionController(speechEngine: engine);

      await _flushAsyncWork();
      await controller.startVoiceInput();
      engine.emitEvent(
        const SpeechEngineEvent(
          type: SpeechEngineEventType.partialResult,
          note: 'Partial preview updated.',
          transcriptText: 'hello world',
        ),
      );
      await _flushAsyncWork();

      engine.emitEvent(
        const SpeechEngineEvent(
          type: SpeechEngineEventType.finalizing,
          note: 'The recognizer stopped listening and is finalizing.',
        ),
      );
      await _flushAsyncWork();
      expect(controller.state.status, SpeechSessionStatus.finalizing);

      engine.emitEvent(
        const SpeechEngineEvent(
          type: SpeechEngineEventType.finalResult,
          note: 'Final transcript is now stable.',
          transcriptText: 'hello world',
        ),
      );
      await _flushAsyncWork();

      expect(controller.state.status, SpeechSessionStatus.readyToSend);
      expect(
        controller.state.confirmationStage,
        SpeechConfirmationStage.review,
      );
      expect(controller.state.partialTranscript, isEmpty);
      expect(controller.state.finalTranscript, 'hello world');
      expect(controller.state.candidateTranscript, 'hello world');
      expect(controller.state.confirmedCandidateTranscript, isEmpty);
      expect(controller.state.primaryActionEnabled, isFalse);
      expect(controller.state.primaryActionLabel, '先审阅下方文本');

      controller.dispose();
    },
  );

  test('requests microphone permission before starting speech input', () async {
    final engine = _FakeSpeechEngine(
      availability: const SpeechAvailability(
        permissionStatus: SpeechPermissionStatus.denied,
        recognizerAvailable: true,
        supportsOnDevice: true,
        selectedMode: SpeechRecognizerMode.onDevice,
        note: 'Microphone permission is required before speech can start.',
      ),
      availabilityAfterPermissionRequest: const SpeechAvailability(
        permissionStatus: SpeechPermissionStatus.granted,
        recognizerAvailable: true,
        supportsOnDevice: true,
        selectedMode: SpeechRecognizerMode.onDevice,
        note: 'Microphone permission is now granted.',
      ),
      permissionRequestResult: SpeechPermissionStatus.granted,
      startReceipt: const SpeechStartReceipt(
        modeUsed: SpeechRecognizerMode.onDevice,
        note: 'Speech recognition started after the permission gate.',
      ),
    );
    final controller = SpeechSessionController(speechEngine: engine);

    await _flushAsyncWork();
    await controller.startVoiceInput();

    expect(engine.permissionRequestCount, 1);
    expect(engine.startCallCount, 1);
    expect(controller.state.status, SpeechSessionStatus.listening);
    expect(controller.state.selectedMode, SpeechRecognizerMode.onDevice);

    controller.dispose();
  });

  test(
    'opens Android settings after microphone permission is permanently denied',
    () async {
      final engine = _FakeSpeechEngine(
        availability: const SpeechAvailability(
          permissionStatus: SpeechPermissionStatus.denied,
          recognizerAvailable: true,
          supportsOnDevice: true,
          selectedMode: SpeechRecognizerMode.onDevice,
          note: 'Microphone permission is required before speech can start.',
        ),
        availabilityAfterPermissionRequest: const SpeechAvailability(
          permissionStatus: SpeechPermissionStatus.permanentlyDenied,
          recognizerAvailable: true,
          supportsOnDevice: true,
          selectedMode: SpeechRecognizerMode.onDevice,
          note: 'Android is no longer showing the runtime prompt.',
        ),
        permissionRequestResult: SpeechPermissionStatus.permanentlyDenied,
      );
      final controller = SpeechSessionController(speechEngine: engine);

      await _flushAsyncWork();
      await controller.startVoiceInput();

      expect(controller.state.status, SpeechSessionStatus.permissionRequired);
      expect(
        controller.state.permissionStatus,
        SpeechPermissionStatus.permanentlyDenied,
      );
      expect(controller.state.primaryActionLabel, '打开系统设置');

      await controller.handlePrimaryAction();

      expect(engine.openSettingsCount, 1);
      expect(controller.state.message, contains('打开应用设置页'));

      await controller.handlePrimaryAction();

      expect(engine.openSettingsCount, 1);
      expect(engine.inspectCount, greaterThanOrEqualTo(2));
      expect(controller.state.primaryActionLabel, '打开系统设置');

      controller.dispose();
    },
  );

  test('moves into recoverableError when finalization times out', () async {
    final engine = _FakeSpeechEngine(
      availability: const SpeechAvailability(
        permissionStatus: SpeechPermissionStatus.granted,
        recognizerAvailable: true,
        supportsOnDevice: true,
        selectedMode: SpeechRecognizerMode.onDevice,
        note: 'Speech is ready.',
      ),
    );
    final controller = SpeechSessionController(
      speechEngine: engine,
      finalizingTimeout: const Duration(milliseconds: 20),
    );

    await _flushAsyncWork();
    await controller.startVoiceInput();
    engine.emitEvent(
      const SpeechEngineEvent(
        type: SpeechEngineEventType.partialResult,
        note: 'Partial preview updated.',
        transcriptText: 'draft text',
      ),
    );
    await _flushAsyncWork();
    engine.emitEvent(
      const SpeechEngineEvent(
        type: SpeechEngineEventType.finalizing,
        note: 'The recognizer stopped listening and is finalizing.',
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 40));

    expect(controller.state.status, SpeechSessionStatus.recoverableError);
    expect(controller.state.partialTranscript, 'draft text');
    expect(controller.state.finalTranscript, isEmpty);
    expect(controller.state.primaryActionLabel, '重新开始录入');

    controller.dispose();
  });

  test(
    'moves into recoverableError when recognizer reports a recoverable failure',
    () async {
      final engine = _FakeSpeechEngine(
        availability: const SpeechAvailability(
          permissionStatus: SpeechPermissionStatus.granted,
          recognizerAvailable: true,
          supportsOnDevice: true,
          selectedMode: SpeechRecognizerMode.onDevice,
          note: 'Speech is ready.',
        ),
      );
      final controller = SpeechSessionController(speechEngine: engine);

      await _flushAsyncWork();
      await controller.startVoiceInput();
      engine.emitEvent(
        const SpeechEngineEvent(
          type: SpeechEngineEventType.partialResult,
          note: 'Partial preview updated.',
          transcriptText: 'draft text',
        ),
      );
      await _flushAsyncWork();
      engine.emitEvent(
        const SpeechEngineEvent(
          type: SpeechEngineEventType.recognizerError,
          note: 'The recognizer lost the session.',
          errorCode: 'network',
        ),
      );
      await _flushAsyncWork();

      expect(controller.state.status, SpeechSessionStatus.recoverableError);
      expect(controller.state.partialTranscript, 'draft text');
      expect(controller.state.message, contains('再开始下一次录入'));

      controller.dispose();
    },
  );

  test(
    'refuses hidden capture when the app is not in the foreground',
    () async {
      final engine = _FakeSpeechEngine(
        availability: const SpeechAvailability(
          permissionStatus: SpeechPermissionStatus.granted,
          recognizerAvailable: true,
          supportsOnDevice: true,
          selectedMode: SpeechRecognizerMode.onDevice,
          note: 'Speech is otherwise ready.',
        ),
      );
      final controller = SpeechSessionController(
        speechEngine: engine,
        initialLifecycleState: AppLifecycleState.paused,
      );

      await _flushAsyncWork();
      await controller.startVoiceInput();

      expect(controller.state.status, SpeechSessionStatus.foregroundRequired);
      expect(controller.state.message, contains('位于前台可见'));
      expect(engine.startCallCount, 0);

      controller.dispose();
    },
  );

  test(
    're-checks availability instead of starting recognition from unavailable state',
    () async {
      final engine = _FakeSpeechEngine(
        availability: const SpeechAvailability(
          permissionStatus: SpeechPermissionStatus.granted,
          recognizerAvailable: false,
          supportsOnDevice: false,
          note: 'This device does not expose a compatible recognizer.',
        ),
      );
      final controller = SpeechSessionController(speechEngine: engine);

      await _flushAsyncWork();
      expect(controller.state.status, SpeechSessionStatus.unavailable);

      await controller.handlePrimaryAction();

      expect(engine.inspectCount, greaterThanOrEqualTo(2));
      expect(engine.startCallCount, 0);

      controller.dispose();
    },
  );

  test(
    'canceling edit restores the recognizer final as the local candidate',
    () async {
      final controller = await _createControllerWithReviewedFinal();

      controller.beginCandidateEditing();
      controller.updateCandidateDraft('hello edited world');

      expect(
        controller.state.confirmationStage,
        SpeechConfirmationStage.editing,
      );
      expect(controller.state.candidateTranscript, 'hello edited world');

      controller.cancelCandidateEditing();

      expect(
        controller.state.confirmationStage,
        SpeechConfirmationStage.review,
      );
      expect(controller.state.finalTranscript, 'hello world');
      expect(controller.state.candidateTranscript, 'hello world');
      expect(controller.state.confirmedCandidateTranscript, isEmpty);

      controller.dispose();
    },
  );

  test(
    'confirming an edited candidate stages only the edited local text',
    () async {
      final controller = await _createControllerWithReviewedFinal();

      controller.beginCandidateEditing();
      controller.updateCandidateDraft('hello polished world');
      controller.confirmCandidate();

      expect(
        controller.state.confirmationStage,
        SpeechConfirmationStage.confirmed,
      );
      expect(controller.state.finalTranscript, 'hello world');
      expect(controller.state.candidateTranscript, 'hello polished world');
      expect(
        controller.state.confirmedCandidateTranscript,
        'hello polished world',
      );
      expect(controller.state.message, contains('已暂存在本地'));

      controller.beginCandidateEditing();
      controller.updateCandidateDraft('another revision');
      controller.cancelCandidateEditing();

      expect(
        controller.state.confirmationStage,
        SpeechConfirmationStage.confirmed,
      );
      expect(controller.state.candidateTranscript, 'hello polished world');
      expect(
        controller.state.confirmedCandidateTranscript,
        'hello polished world',
      );

      controller.dispose();
    },
  );

  test(
    'discarding a transcript returns to ready state and clears local confirmation data',
    () async {
      final controller = await _createControllerWithReviewedFinal();

      controller.requestDiscardCandidate();

      expect(
        controller.state.confirmationStage,
        SpeechConfirmationStage.discardConfirmation,
      );

      controller.discardCandidate();

      expect(controller.state.status, SpeechSessionStatus.ready);
      expect(controller.state.confirmationStage, SpeechConfirmationStage.none);
      expect(controller.state.partialTranscript, isEmpty);
      expect(controller.state.finalTranscript, isEmpty);
      expect(controller.state.candidateTranscript, isEmpty);
      expect(controller.state.confirmedCandidateTranscript, isEmpty);
      expect(controller.state.message, contains('已在本地丢弃'));

      controller.dispose();
    },
  );

  test(
    'sending a confirmed candidate waits for ack then marks it delivered',
    () async {
      final pairingClient = _FakePairingClient();
      final controller = await _createControllerWithReviewedFinal(
        pairingClient: pairingClient,
      );

      controller.confirmCandidate();
      final sendFuture = controller.sendConfirmedCandidate();
      await _flushAsyncWork();

      expect(controller.state.sendStage, SpeechSendStage.sending);
      expect(pairingClient.sendCallCount, 1);

      pairingClient.completeSend(
        const BridgeSendResult(
          issue: BridgeSendIssue.accepted,
          requestId: '11111111-1111-4111-8111-111111111111',
          message: 'Desktop acknowledged the text request.',
          attempts: 1,
          retryable: false,
          ackSeq: 4,
        ),
      );
      await sendFuture;

      expect(controller.state.sendStage, SpeechSendStage.delivered);
      expect(controller.state.statusLabel, 'Desktop acknowledged');
      expect(controller.state.sendMessage, contains('桌面端'));

      controller.dispose();
    },
  );

  test(
    'does not enqueue duplicate sends while a request is already pending',
    () async {
      final pairingClient = _FakePairingClient();
      final controller = await _createControllerWithReviewedFinal(
        pairingClient: pairingClient,
      );

      controller.confirmCandidate();
      unawaited(controller.sendConfirmedCandidate());
      await _flushAsyncWork();
      await controller.sendConfirmedCandidate();

      expect(pairingClient.sendCallCount, 1);

      pairingClient.completeSend(
        const BridgeSendResult(
          issue: BridgeSendIssue.accepted,
          requestId: '22222222-2222-4222-8222-222222222222',
          message: 'Desktop acknowledged the text request.',
          attempts: 1,
          retryable: false,
        ),
      );
      await _flushAsyncWork();

      controller.dispose();
    },
  );

  test('maps transport failure into retryable desktop-send state', () async {
    final pairingClient = _FakePairingClient();
    final controller = await _createControllerWithReviewedFinal(
      pairingClient: pairingClient,
    );

    controller.confirmCandidate();
    final sendFuture = controller.sendConfirmedCandidate();
    await _flushAsyncWork();

    pairingClient.completeSend(
      const BridgeSendResult(
        issue: BridgeSendIssue.connectionFailed,
        requestId: '33333333-3333-4333-8333-333333333333',
        message: 'The trusted bridge is offline.',
        attempts: 1,
        retryable: true,
        remoteCode: ProtocolErrorCode.protocolSeqMismatch,
      ),
    );
    await sendFuture;

    expect(controller.state.sendStage, SpeechSendStage.failedConnection);
    expect(controller.state.canRetrySend, isTrue);
    expect(controller.state.message, contains('offline'));

    controller.dispose();
  });

  test(
    'keeps the confirmed candidate staged locally and escalates guidance after repeated send failure',
    () async {
      final pairingClient = _FakePairingClient();
      final controller = await _createControllerWithReviewedFinal(
        pairingClient: pairingClient,
      );

      controller.confirmCandidate();
      final firstSend = controller.sendConfirmedCandidate();
      await _flushAsyncWork();

      pairingClient.completeSend(
        const BridgeSendResult(
          issue: BridgeSendIssue.connectionFailed,
          requestId: '34333333-3333-4333-8333-333333333333',
          message: 'The trusted bridge is offline.',
          attempts: 2,
          retryable: true,
          remoteCode: ProtocolErrorCode.protocolSeqMismatch,
        ),
      );
      await firstSend;

      final retrySend = controller.retrySendCandidate();
      await _flushAsyncWork();
      pairingClient.completeSend(
        const BridgeSendResult(
          issue: BridgeSendIssue.connectionFailed,
          requestId: '36333333-3333-4333-8333-333333333333',
          message: 'The trusted bridge is still offline.',
          attempts: 1,
          retryable: true,
          remoteCode: ProtocolErrorCode.protocolSeqMismatch,
        ),
      );
      await retrySend;

      expect(controller.state.sendStage, SpeechSendStage.failedConnection);
      expect(controller.state.confirmedCandidateTranscript, 'hello world');
      expect(controller.state.primaryActionEnabled, isFalse);
      expect(controller.state.primaryActionLabel, '请使用下方发送操作');
      expect(controller.state.message, contains('保留在本地'));
      expect(controller.state.shouldEscalateToDiagnostics, isTrue);

      controller.dispose();
    },
  );

  test(
    'maps send timeout into an unknown-delivery state without enabling retry',
    () async {
      final pairingClient = _FakePairingClient();
      final controller = await _createControllerWithReviewedFinal(
        pairingClient: pairingClient,
      );

      controller.confirmCandidate();
      final sendFuture = controller.sendConfirmedCandidate();
      await _flushAsyncWork();

      pairingClient.completeSend(
        const BridgeSendResult(
          issue: BridgeSendIssue.timedOut,
          requestId: '35333333-3333-4333-8333-333333333333',
          message: 'Desktop acknowledgement timed out.',
          attempts: 1,
          retryable: false,
        ),
      );
      await sendFuture;

      expect(controller.state.sendStage, SpeechSendStage.timedOut);
      expect(controller.state.canRetrySend, isFalse);
      expect(controller.state.confirmedCandidateTranscript, 'hello world');
      expect(controller.state.message, contains('不会自动重发'));

      controller.dispose();
    },
  );

  test(
    'retry action re-enqueues the confirmed candidate after a transport failure',
    () async {
      final pairingClient = _FakePairingClient();
      final controller = await _createControllerWithReviewedFinal(
        pairingClient: pairingClient,
      );

      controller.confirmCandidate();
      final firstSend = controller.sendConfirmedCandidate();
      await _flushAsyncWork();
      pairingClient.completeSend(
        const BridgeSendResult(
          issue: BridgeSendIssue.connectionFailed,
          requestId: '44444444-4444-4444-8444-444444444444',
          message: 'The trusted bridge is offline.',
          attempts: 1,
          retryable: true,
        ),
      );
      await firstSend;

      final retrySend = controller.retrySendCandidate();
      await _flushAsyncWork();

      expect(pairingClient.sendCallCount, 2);
      expect(controller.state.sendStage, SpeechSendStage.sending);

      pairingClient.completeSend(
        const BridgeSendResult(
          issue: BridgeSendIssue.accepted,
          requestId: '55555555-5555-4555-8555-555555555555',
          message: 'Desktop acknowledged the text request.',
          attempts: 1,
          retryable: false,
        ),
      );
      await retrySend;

      expect(controller.state.sendStage, SpeechSendStage.delivered);

      controller.dispose();
    },
  );

  test(
    'stages typed compatibility text and reuses the send pipeline when speech is unavailable',
    () async {
      final pairingClient = _FakePairingClient();
      final controller = SpeechSessionController(
        speechEngine: _FakeSpeechEngine(
          availability: const SpeechAvailability(
            permissionStatus: SpeechPermissionStatus.granted,
            recognizerAvailable: false,
            supportsOnDevice: false,
            note: 'This device does not expose a compatible recognizer.',
          ),
        ),
        pairingClient: pairingClient,
      );

      await _flushAsyncWork();
      expect(controller.state.status, SpeechSessionStatus.unavailable);
      expect(controller.state.canUseCompatibilityFallback, isTrue);

      controller.updateCompatibilityDraft('typed fallback text');
      controller.stageCompatibilityDraft();

      expect(controller.state.status, SpeechSessionStatus.readyToSend);
      expect(controller.state.textSource, SpeechTextSource.compatibility);
      expect(controller.state.candidateTranscript, 'typed fallback text');
      expect(controller.state.finalTranscript, isEmpty);

      controller.confirmCandidate();
      final sendFuture = controller.sendConfirmedCandidate();
      await _flushAsyncWork();

      expect(pairingClient.sendCallCount, 1);

      pairingClient.completeSend(
        const BridgeSendResult(
          issue: BridgeSendIssue.accepted,
          requestId: '66666666-6666-4666-8666-666666666666',
          message: 'Desktop acknowledged the text request.',
          attempts: 1,
          retryable: false,
        ),
      );
      await sendFuture;

      expect(controller.state.sendStage, SpeechSendStage.delivered);
      expect(controller.state.primaryActionLabel, '输入另一段文本');

      controller.dispose();
    },
  );

  test(
    'discarding a typed compatibility candidate restores the unavailable fallback state',
    () async {
      final controller = SpeechSessionController(
        speechEngine: _FakeSpeechEngine(
          availability: const SpeechAvailability(
            permissionStatus: SpeechPermissionStatus.granted,
            recognizerAvailable: false,
            supportsOnDevice: false,
            note: 'This device does not expose a compatible recognizer.',
          ),
        ),
      );

      await _flushAsyncWork();
      controller.updateCompatibilityDraft('typed fallback text');
      controller.stageCompatibilityDraft();
      controller.requestDiscardCandidate();
      controller.discardCandidate();

      expect(controller.state.status, SpeechSessionStatus.unavailable);
      expect(controller.state.showConfirmationCard, isFalse);
      expect(controller.state.compatibilityDraft, isEmpty);
      expect(controller.state.canUseCompatibilityFallback, isTrue);

      controller.dispose();
    },
  );

  test(
    'restores the trusted desktop on init and when the app resumes',
    () async {
      final pairingClient = _FakePairingClient();
      final controller = SpeechSessionController(
        speechEngine: _FakeSpeechEngine(
          availability: const SpeechAvailability(
            permissionStatus: SpeechPermissionStatus.granted,
            recognizerAvailable: true,
            supportsOnDevice: true,
            selectedMode: SpeechRecognizerMode.onDevice,
            note: 'Speech is ready.',
          ),
        ),
        pairingClient: pairingClient,
      );

      await _flushAsyncWork();
      expect(pairingClient.restoreCallCount, 1);

      await controller.updateLifecycleState(AppLifecycleState.paused);
      await controller.updateLifecycleState(AppLifecycleState.resumed);
      await _flushAsyncWork();

      expect(pairingClient.restoreCallCount, 2);

      controller.dispose();
    },
  );

  test(
    'coalesces repeated restore requests while a restore is already in flight',
    () async {
      final pairingClient = _SlowRestorePairingClient();
      final controller = SpeechSessionController(
        speechEngine: _FakeSpeechEngine(
          availability: const SpeechAvailability(
            permissionStatus: SpeechPermissionStatus.granted,
            recognizerAvailable: true,
            supportsOnDevice: true,
            selectedMode: SpeechRecognizerMode.onDevice,
            note: 'Speech is ready.',
          ),
        ),
        pairingClient: pairingClient,
      );

      await _flushAsyncWork();
      expect(pairingClient.restoreCallCount, 1);

      await controller.updateLifecycleState(AppLifecycleState.paused);
      await controller.updateLifecycleState(AppLifecycleState.resumed);
      await controller.updateLifecycleState(AppLifecycleState.resumed);
      await _flushAsyncWork();

      expect(pairingClient.restoreCallCount, 1);

      pairingClient.completeRestore();
      await _flushAsyncWork();
      await controller.updateLifecycleState(AppLifecycleState.resumed);
      await _flushAsyncWork();

      expect(pairingClient.restoreCallCount, 2);

      controller.dispose();
    },
  );

  test(
    'auto-sends stable manual text after debounce when review mode is off',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'speech_review_before_send': false,
      });
      final pairingClient = _FakePairingClient();
      final controller = SpeechSessionController(
        speechEngine: _FakeSpeechEngine(
          availability: const SpeechAvailability(
            permissionStatus: SpeechPermissionStatus.granted,
            recognizerAvailable: true,
            supportsOnDevice: true,
            selectedMode: SpeechRecognizerMode.onDevice,
            note: 'Speech is ready.',
          ),
        ),
        pairingClient: pairingClient,
      );

      await _flushAsyncWork();
      controller.updateUnifiedText('hello from unified input');
      await Future<void>.delayed(const Duration(milliseconds: 1000));
      await _flushAsyncWork();

      expect(pairingClient.sendCallCount, 1);

      pairingClient.completeSend(
        const BridgeSendResult(
          issue: BridgeSendIssue.accepted,
          requestId: '77777777-7777-4777-8777-777777777777',
          message: 'Desktop acknowledged the text request.',
          attempts: 1,
          retryable: false,
        ),
      );
      await _flushAsyncWork();

      expect(controller.state.sendStage, SpeechSendStage.delivered);
      expect(controller.state.unifiedText, 'hello from unified input');

      controller.dispose();
    },
  );

  test(
    'does not auto-send while manual IME composing is still active',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'speech_review_before_send': false,
      });
      final pairingClient = _FakePairingClient();
      final controller = SpeechSessionController(
        speechEngine: _FakeSpeechEngine(
          availability: const SpeechAvailability(
            permissionStatus: SpeechPermissionStatus.granted,
            recognizerAvailable: true,
            supportsOnDevice: true,
            selectedMode: SpeechRecognizerMode.onDevice,
            note: 'Speech is ready.',
          ),
        ),
        pairingClient: pairingClient,
      );

      await _flushAsyncWork();
      controller.updateUnifiedEditingValue(
        const TextEditingValue(
          text: '你好你好',
          selection: TextSelection.collapsed(offset: 4),
          composing: TextRange(start: 0, end: 4),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 1000));
      await _flushAsyncWork();

      expect(pairingClient.sendCallCount, 0);

      controller.updateUnifiedEditingValue(
        const TextEditingValue(
          text: '你好你好',
          selection: TextSelection.collapsed(offset: 4),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 1000));
      await _flushAsyncWork();

      expect(pairingClient.sendCallCount, 1);

      controller.dispose();
    },
  );

  test(
    'keeps manual auto-send locked after a delivered send until text is cleared',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'speech_review_before_send': false,
      });
      final pairingClient = _FakePairingClient();
      final controller = SpeechSessionController(
        speechEngine: _FakeSpeechEngine(
          availability: const SpeechAvailability(
            permissionStatus: SpeechPermissionStatus.granted,
            recognizerAvailable: true,
            supportsOnDevice: true,
            selectedMode: SpeechRecognizerMode.onDevice,
            note: 'Speech is ready.',
          ),
        ),
        pairingClient: pairingClient,
      );

      await _flushAsyncWork();
      controller.updateUnifiedEditingValue(
        const TextEditingValue(
          text: '你好你好',
          selection: TextSelection.collapsed(offset: 4),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 1000));
      await _flushAsyncWork();
      expect(pairingClient.sendCallCount, 1);

      pairingClient.completeSend(
        const BridgeSendResult(
          issue: BridgeSendIssue.accepted,
          requestId: '88888888-8888-4888-8888-888888888888',
          message: 'Desktop acknowledged the text request.',
          attempts: 1,
          retryable: false,
        ),
      );
      await _flushAsyncWork();
      expect(controller.state.sendStage, SpeechSendStage.delivered);

      controller.updateUnifiedEditingValue(
        const TextEditingValue(
          text: '你好你',
          selection: TextSelection.collapsed(offset: 3),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 1000));
      await _flushAsyncWork();
      expect(pairingClient.sendCallCount, 1);

      controller.updateUnifiedEditingValue(const TextEditingValue());
      await _flushAsyncWork();
      controller.updateUnifiedEditingValue(
        const TextEditingValue(
          text: '新的文本',
          selection: TextSelection.collapsed(offset: 4),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 1000));
      await _flushAsyncWork();

      expect(pairingClient.sendCallCount, 2);

      controller.dispose();
    },
  );

  test(
    'does not auto-send an IME commit after delivered manual text',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'speech_review_before_send': false,
      });
      final pairingClient = _FakePairingClient();
      final controller = SpeechSessionController(
        speechEngine: _FakeSpeechEngine(
          availability: const SpeechAvailability(
            permissionStatus: SpeechPermissionStatus.granted,
            recognizerAvailable: true,
            supportsOnDevice: true,
            selectedMode: SpeechRecognizerMode.onDevice,
            note: 'Speech is ready.',
          ),
        ),
        pairingClient: pairingClient,
      );

      await _flushAsyncWork();
      controller.updateUnifiedEditingValue(
        const TextEditingValue(
          text: '初始文本',
          selection: TextSelection.collapsed(offset: 4),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 1000));
      await _flushAsyncWork();
      expect(pairingClient.sendCallCount, 1);

      pairingClient.completeSend(
        const BridgeSendResult(
          issue: BridgeSendIssue.accepted,
          requestId: '89888888-8888-4888-8888-888888888888',
          message: 'Desktop acknowledged the text request.',
          attempts: 1,
          retryable: false,
        ),
      );
      await _flushAsyncWork();
      expect(controller.state.sendStage, SpeechSendStage.delivered);

      controller.updateUnifiedEditingValue(
        const TextEditingValue(
          text: '初始文本润',
          selection: TextSelection.collapsed(offset: 5),
          composing: TextRange(start: 0, end: 5),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 1000));
      await _flushAsyncWork();
      expect(pairingClient.sendCallCount, 1);

      controller.updateUnifiedEditingValue(
        const TextEditingValue(
          text: '初始文本润色',
          selection: TextSelection.collapsed(offset: 6),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 1000));
      await _flushAsyncWork();
      expect(pairingClient.sendCallCount, 1);

      controller.dispose();
    },
  );
}

Future<void> _flushAsyncWork() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

Future<SpeechSessionController> _createControllerWithReviewedFinal({
  PairingClient? pairingClient,
}) async {
  final engine = _FakeSpeechEngine(
    availability: const SpeechAvailability(
      permissionStatus: SpeechPermissionStatus.granted,
      recognizerAvailable: true,
      supportsOnDevice: true,
      selectedMode: SpeechRecognizerMode.onDevice,
      note: 'Speech is ready.',
    ),
    startReceipt: const SpeechStartReceipt(
      modeUsed: SpeechRecognizerMode.onDevice,
      note: 'Speech recognition started.',
    ),
  );
  final controller = SpeechSessionController(
    speechEngine: engine,
    pairingClient: pairingClient,
  );

  await _flushAsyncWork();
  await controller.startVoiceInput();
  engine.emitEvent(
    const SpeechEngineEvent(
      type: SpeechEngineEventType.finalResult,
      note: 'Final transcript is now stable.',
      transcriptText: 'hello world',
    ),
  );
  await _flushAsyncWork();

  return controller;
}

class _FakePairingClient implements PairingClient {
  final StreamController<PairingTransportException> _failures =
      StreamController<PairingTransportException>.broadcast();
  final StreamController<PairingApproval> _approvals =
      StreamController<PairingApproval>.broadcast();
  final StreamController<BridgeConnectionState> _connectionStates =
      StreamController<BridgeConnectionState>.broadcast();
  Completer<BridgeSendResult>? _pendingSend;
  int sendCallCount = 0;
  int restoreCallCount = 0;

  final BridgeConnectionState _currentConnectionState =
      BridgeConnectionState.connected(
        note: 'Desktop acknowledged the bridge probe.',
        pcName: 'Office Desktop',
        endpoint: Uri.parse('wss://192.168.1.40:38473/ws'),
        sessionId: '44444444-4444-4444-8444-444444444444',
        lastAckSeq: 2,
      );

  @override
  Stream<PairingApproval> get approvals => _approvals.stream;

  @override
  Stream<BridgeConnectionState> get connectionStates =>
      _connectionStates.stream;

  @override
  BridgeConnectionState get currentConnectionState => _currentConnectionState;

  @override
  Stream<PairingTransportException> get failures => _failures.stream;

  void completeSend(BridgeSendResult result) {
    _pendingSend?.complete(result);
    _pendingSend = null;
  }

  @override
  Future<void> clearPendingPairing() async {}

  @override
  Future<void> dispose() async {
    await _failures.close();
    await _approvals.close();
    await _connectionStates.close();
  }

  @override
  Future<void> restoreTrustedSession() async {
    restoreCallCount += 1;
  }

  @override
  Future<BridgeSendResult> sendConfirmedText(String text) {
    sendCallCount += 1;
    final completer = Completer<BridgeSendResult>();
    _pendingSend = completer;
    return completer.future;
  }

  @override
  Future<PairingSubmissionReceipt> submitPairRequest(PairingQrPayload payload) {
    throw UnimplementedError('submitPairRequest is not used in speech tests.');
  }
}

class _SlowRestorePairingClient extends _FakePairingClient {
  Completer<void>? _pendingRestore;

  @override
  Future<void> restoreTrustedSession() {
    restoreCallCount += 1;
    _pendingRestore ??= Completer<void>();
    return _pendingRestore!.future;
  }

  void completeRestore() {
    _pendingRestore?.complete();
    _pendingRestore = null;
  }
}

class _FakeSpeechEngine implements SpeechEngine {
  _FakeSpeechEngine({
    required this.availability,
    this.availabilityAfterPermissionRequest,
    SpeechPermissionStatus? permissionRequestResult,
    SpeechStartReceipt? startReceipt,
  }) : _permissionRequestResult =
           permissionRequestResult ?? availability.permissionStatus,
       _startReceipt =
           startReceipt ??
           SpeechStartReceipt(
             modeUsed:
                 availability.selectedMode ??
                 SpeechRecognizerMode.networkBacked,
             note: 'Speech recognition started.',
           );

  SpeechAvailability availability;
  final SpeechAvailability? availabilityAfterPermissionRequest;
  final SpeechPermissionStatus _permissionRequestResult;
  final SpeechStartReceipt _startReceipt;
  final StreamController<SpeechEngineEvent> _events =
      StreamController<SpeechEngineEvent>.broadcast();

  int inspectCount = 0;
  int openSettingsCount = 0;
  int startCallCount = 0;
  int permissionRequestCount = 0;

  @override
  Stream<SpeechEngineEvent> get events => _events.stream;

  @override
  Future<void> dispose() async {
    await _events.close();
  }

  void emitEvent(SpeechEngineEvent event) {
    _events.add(event);
  }

  @override
  Future<SpeechAvailability> inspectAvailability() async {
    inspectCount += 1;
    return availability;
  }

  @override
  Future<SpeechPermissionStatus> requestMicrophonePermission() async {
    permissionRequestCount += 1;
    if (availabilityAfterPermissionRequest != null) {
      availability = availabilityAfterPermissionRequest!;
    }
    return _permissionRequestResult;
  }

  @override
  Future<void> openApplicationSettings() async {
    openSettingsCount += 1;
  }

  @override
  Future<SpeechStartReceipt> startForegroundRecognition() async {
    startCallCount += 1;
    return _startReceipt;
  }

  @override
  Future<void> stopRecognition() async {}
}
