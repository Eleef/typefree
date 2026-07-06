import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/dependencies.dart';
import 'package:mobile/core/control/mobile_automation_controller.dart';
import 'package:mobile/core/protocol/codec.dart';
import 'package:mobile/core/protocol/message_models.dart';
import 'package:mobile/core/services/pc_link_client.dart';
import 'package:mobile/core/services/speech_engine.dart';
import 'package:mobile/features/pairing/pairing_controller.dart';
import 'package:mobile/features/speech_input/speech_input_screen.dart';
import 'package:mobile/features/speech_input/speech_session_controller.dart';
import 'package:mobile/features/speech_input/speech_session_state.dart';
import 'package:mobile/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets(
    'shows the simplified home surface with voice, text, and settings entry points',
    (tester) async {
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
      final pairingClient = _IdlePairingClient();
      final controller = SpeechSessionController(
        speechEngine: engine,
        pairingClient: pairingClient,
      );

      await tester.pump();
      await controller.startVoiceInput();
      engine.emitEvent(
        const SpeechEngineEvent(
          type: SpeechEngineEventType.finalResult,
          note: 'Final transcript is now stable.',
          transcriptText: 'hello world',
        ),
      );
      await tester.pump();

      final dependencies = AppDependencies(
        appVersion: '0.1.0+1',
        pairingController: PairingController(
          protocolCodec: const PairingProtocolCodec(),
          pairingClient: pairingClient,
          disposePairingClient: false,
          restoreTrustedSessionOnInit: false,
        ),
        speechSessionController: controller,
        mobileAutomationController: MobileAutomationController(
          protocolCodec: const PairingProtocolCodec(),
          pairingClient: pairingClient,
          speechSessionController: controller,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: SpeechInputScreen(dependencies: dependencies),
        ),
      );
      await tester.pump();

      expect(find.text('输入桥接'), findsOneWidget);
      expect(find.text('按住说话'), findsOneWidget);
      expect(find.text('发送 / 同步到 Windows'), findsOneWidget);
      expect(find.text('输入'), findsOneWidget);
      expect(find.byIcon(Icons.settings_outlined), findsWidgets);
      expect(find.text('hello world'), findsWidgets);
    },
  );

  testWidgets(
    'keeps the simplified text surface visible when speech is unavailable',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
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
      await tester.pump();
      final pairingClient = _IdlePairingClient();

      final dependencies = AppDependencies(
        appVersion: '0.1.0+1',
        pairingController: PairingController(
          protocolCodec: const PairingProtocolCodec(),
          pairingClient: pairingClient,
          disposePairingClient: false,
          restoreTrustedSessionOnInit: false,
        ),
        speechSessionController: controller,
        mobileAutomationController: MobileAutomationController(
          protocolCodec: const PairingProtocolCodec(),
          pairingClient: pairingClient,
          speechSessionController: controller,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: SpeechInputScreen(dependencies: dependencies),
        ),
      );
      await tester.pumpAndSettle();

      expect(controller.state.status, SpeechSessionStatus.unavailable);
      expect(find.text('按住说话'), findsOneWidget);
      expect(find.text('发送 / 同步到 Windows'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, '在此输入或粘贴文本...'),
        'typed fallback text',
      );
      await tester.pump();
      expect(find.text('typed fallback text'), findsOneWidget);
    },
  );

  testWidgets(
    'only shows recovery surface for failed bridge states instead of every unpaired state',
    (tester) async {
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
        pairingClient: _IdlePairingClient(),
      );
      await tester.pump();
      final pairingClient = _IdlePairingClient();

      final dependencies = AppDependencies(
        appVersion: '0.1.0+1',
        pairingController: PairingController(
          protocolCodec: const PairingProtocolCodec(),
          pairingClient: pairingClient,
          disposePairingClient: false,
          restoreTrustedSessionOnInit: false,
        ),
        speechSessionController: controller,
        mobileAutomationController: MobileAutomationController(
          protocolCodec: const PairingProtocolCodec(),
          pairingClient: pairingClient,
          speechSessionController: controller,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: SpeechInputScreen(dependencies: dependencies),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('连接状态'), findsNothing);
      expect(find.text('恢复处理'), findsNothing);
    },
  );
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
    throw UnimplementedError('Not used in speech input screen test.');
  }

  @override
  Future<void> restoreTrustedSession() async {}

  @override
  Future<BridgeSendResult> sendConfirmedText(String text) async {
    throw UnimplementedError('Not used in speech input screen test.');
  }
}

class _FakeSpeechEngine implements SpeechEngine {
  _FakeSpeechEngine({
    required this.availability,
    SpeechStartReceipt? startReceipt,
  }) : _startReceipt =
           startReceipt ??
           SpeechStartReceipt(
             modeUsed:
                 availability.selectedMode ??
                 SpeechRecognizerMode.networkBacked,
             note: 'Speech recognition started.',
           );

  final SpeechAvailability availability;
  final SpeechStartReceipt _startReceipt;
  final StreamController<SpeechEngineEvent> _events =
      StreamController<SpeechEngineEvent>.broadcast();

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
  Future<SpeechAvailability> inspectAvailability() async => availability;

  @override
  Future<SpeechPermissionStatus> requestMicrophonePermission() async =>
      availability.permissionStatus;

  @override
  Future<void> openApplicationSettings() async {}

  @override
  Future<SpeechStartReceipt> startForegroundRecognition() async =>
      _startReceipt;

  @override
  Future<void> stopRecognition() async {}
}
