import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/dependencies.dart';
import 'package:mobile/core/control/mobile_automation_controller.dart';
import 'package:mobile/core/protocol/codec.dart';
import 'package:mobile/core/protocol/message_models.dart';
import 'package:mobile/core/services/pc_link_client.dart';
import 'package:mobile/core/services/speech_engine.dart';
import 'package:mobile/features/pairing/pairing_controller.dart';
import 'package:mobile/features/pairing/pairing_screen.dart';
import 'package:mobile/features/settings/mobile_settings_screen.dart';
import 'package:mobile/features/speech_input/speech_input_screen.dart';
import 'package:mobile/features/speech_input/speech_session_controller.dart';
import 'package:mobile/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final capturePrototypes =
      Platform.environment['TYPEFREE_CAPTURE_PROTOTYPES'] == 'true';

  setUpAll(() async {
    if (!capturePrototypes) {
      return;
    }
    await _loadScreenshotFont();
  });

  testWidgets('captures prototype-aligned mobile home', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    _configurePhoneViewport(tester);
    final homeDependencies = _buildDependencies();
    await _captureAndDispose(
      tester,
      dependencies: homeDependencies,
      widget: SpeechInputScreen(dependencies: homeDependencies),
      fileName: 'mobile-home.png',
    );
  }, skip: !capturePrototypes);

  testWidgets('captures prototype-aligned mobile pairing', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    _configurePhoneViewport(tester);
    final pairingDependencies = _buildDependencies();
    await _captureAndDispose(
      tester,
      dependencies: pairingDependencies,
      widget: PairingScreen(dependencies: pairingDependencies),
      fileName: 'mobile-pairing.png',
    );
  }, skip: !capturePrototypes);

  testWidgets('captures prototype-aligned mobile settings', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    _configurePhoneViewport(tester);
    final settingsDependencies = _buildDependencies();
    await _captureAndDispose(
      tester,
      dependencies: settingsDependencies,
      widget: MobileSettingsScreen(dependencies: settingsDependencies),
      fileName: 'mobile-settings.png',
    );
  }, skip: !capturePrototypes);
}

Future<void> _loadScreenshotFont() async {
  final bytes = File('C:/Windows/Fonts/msyh.ttc').readAsBytesSync();
  final loader = FontLoader('ScreenshotCjk')
    ..addFont(
      Future<ByteData>.value(ByteData.sublistView(Uint8List.fromList(bytes))),
    );
  await loader.load();

  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot == null || flutterRoot.isEmpty) {
    throw StateError(
      'FLUTTER_ROOT is required for prototype screenshot tests.',
    );
  }
  final materialIcons = File(
    '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ).readAsBytesSync();
  final iconLoader = FontLoader('MaterialIcons')
    ..addFont(
      Future<ByteData>.value(
        ByteData.sublistView(Uint8List.fromList(materialIcons)),
      ),
    );
  await iconLoader.load();

  final latinBytes = File('C:/Windows/Fonts/segoeui.ttf').readAsBytesSync();
  final latinLoader = FontLoader('ScreenshotLatin')
    ..addFont(
      Future<ByteData>.value(
        ByteData.sublistView(Uint8List.fromList(latinBytes)),
      ),
    );
  await latinLoader.load();
}

void _configurePhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(430, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> _captureAndDispose(
  WidgetTester tester, {
  required AppDependencies dependencies,
  required Widget widget,
  required String fileName,
}) async {
  final outputDir = Directory('../../.codex-run/prototype-screenshots');
  outputDir.createSync(recursive: true);
  await _capture(
    tester,
    widget: widget,
    outputPath: '${outputDir.path}/$fileName',
  );
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await dependencies.dispose();
}

Future<void> _capture(
  WidgetTester tester, {
  required Widget widget,
  required String outputPath,
}) async {
  final repaintKey = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('zh', 'CN'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: ThemeData(fontFamily: 'ScreenshotCjk', useMaterial3: true),
      home: RepaintBoundary(
        key: repaintKey,
        child: _PrototypePhoneFrame(child: widget),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));

  final boundary =
      repaintKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 2);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File(outputPath).writeAsBytesSync(bytes!.buffer.asUint8List());
}

class _PrototypePhoneFrame extends StatelessWidget {
  const _PrototypePhoneFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFFEAF3F0),
      child: Center(
        child: Container(
          width: 390,
          height: 844,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: const Color(0xFF101828),
            borderRadius: BorderRadius.circular(38),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 22,
                offset: Offset(0, 12),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(30),
            child: ColoredBox(
              color: const Color(0xFFF7FAF8),
              child: Column(
                children: [
                  const _PrototypeStatusBar(),
                  Expanded(child: child),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PrototypeStatusBar extends StatelessWidget {
  const _PrototypeStatusBar();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      color: const Color(0xFFF7FAF8),
      child: const Row(
        children: [
          Text(
            '9:41',
            style: TextStyle(
              fontFamily: 'ScreenshotLatin',
              color: Color(0xFF111827),
              decoration: TextDecoration.none,
              decorationColor: Colors.transparent,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
          Spacer(),
          Icon(
            Icons.signal_cellular_alt_rounded,
            size: 14,
            color: Color(0xFF111827),
          ),
          SizedBox(width: 4),
          Icon(Icons.wifi_rounded, size: 14, color: Color(0xFF111827)),
          SizedBox(width: 4),
          Icon(Icons.battery_full_rounded, size: 16, color: Color(0xFF111827)),
        ],
      ),
    );
  }
}

AppDependencies _buildDependencies() {
  const protocolCodec = PairingProtocolCodec();
  final pairingClient = _ScreenshotPairingClient();
  final speechController = SpeechSessionController(
    speechEngine: _ScreenshotSpeechEngine(),
    pairingClient: pairingClient,
  );
  final pairingController = PairingController(
    protocolCodec: protocolCodec,
    pairingClient: pairingClient,
    disposePairingClient: false,
    restoreTrustedSessionOnInit: false,
  );
  return AppDependencies(
    appVersion: '0.1.0+1',
    pairingController: pairingController,
    speechSessionController: speechController,
    mobileAutomationController: MobileAutomationController(
      protocolCodec: protocolCodec,
      pairingClient: pairingClient,
      speechSessionController: speechController,
    ),
    pairingScannerBuilder:
        ({required ValueChanged<String> onValueDetected, bool enabled = true}) {
          return Container(
            color: const Color(0xFF5F6974),
            alignment: Alignment.center,
            child: const Icon(
              Icons.qr_code_2_rounded,
              color: Colors.white,
              size: 96,
            ),
          );
        },
    ownedPairingClient: pairingClient,
  );
}

class _ScreenshotPairingClient implements PairingClient {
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
      BridgeConnectionState.connected(
        note: '上次同步：刚刚',
        pcName: 'DESKTOP-F73H2K9',
        endpoint: Uri.parse('wss://192.168.1.105:38473/ws'),
        sessionId: '22222222-2222-4222-8222-222222222222',
        lastAckSeq: 2,
      );

  @override
  Future<void> clearPendingPairing() async {}

  @override
  Future<void> dispose() async {}

  @override
  Future<void> restoreTrustedSession() async {}

  @override
  Future<BridgeSendResult> sendConfirmedText(String text) async {
    return BridgeSendResult(
      issue: BridgeSendIssue.accepted,
      requestId: 'screenshot-request',
      message: '已投递',
      attempts: 1,
      retryable: false,
    );
  }

  @override
  Future<PairingSubmissionReceipt> submitPairRequest(PairingQrPayload payload) {
    throw UnimplementedError();
  }
}

class _ScreenshotSpeechEngine implements SpeechEngine {
  @override
  Stream<SpeechEngineEvent> get events =>
      const Stream<SpeechEngineEvent>.empty();

  @override
  Future<void> dispose() async {}

  @override
  Future<SpeechAvailability> inspectAvailability() async {
    return const SpeechAvailability(
      permissionStatus: SpeechPermissionStatus.granted,
      recognizerAvailable: true,
      supportsOnDevice: true,
      selectedMode: SpeechRecognizerMode.onDevice,
      note: 'ready',
    );
  }

  @override
  Future<void> openApplicationSettings() async {}

  @override
  Future<SpeechPermissionStatus> requestMicrophonePermission() async =>
      SpeechPermissionStatus.granted;

  @override
  Future<SpeechStartReceipt> startForegroundRecognition() async {
    return const SpeechStartReceipt(
      modeUsed: SpeechRecognizerMode.onDevice,
      note: 'started',
    );
  }

  @override
  Future<void> stopRecognition() async {}
}
