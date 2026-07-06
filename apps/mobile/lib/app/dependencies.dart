import 'package:mobile/core/protocol/codec.dart';
import 'package:mobile/core/control/mobile_automation_controller.dart';
import 'package:mobile/core/services/pc_link_client.dart';
import 'package:mobile/core/services/secure_pairing_store.dart';
import 'package:mobile/core/services/speech_engine.dart';
import 'package:mobile/features/pairing/pairing_controller.dart';
import 'package:mobile/features/pairing/qr_scanner_adapter.dart';
import 'package:mobile/features/speech_input/speech_session_controller.dart';
import 'package:mobile/features/speech_input/speech_settings_store.dart';

import 'locale_controller.dart';

class AppDependencies {
  AppDependencies({
    required this.appVersion,
    required this.pairingController,
    required this.speechSessionController,
    required this.mobileAutomationController,
    LocaleController? localeController,
    PairingScannerBuilder? pairingScannerBuilder,
    PairingClient? ownedPairingClient,
  }) : localeController = localeController ?? LocaleController(),
       pairingScannerBuilder =
           pairingScannerBuilder ?? defaultPairingScannerBuilder,
       _ownedPairingClient = ownedPairingClient;

  factory AppDependencies.bootstrap() {
    const protocolCodec = PairingProtocolCodec();
    final pairingClient = PcLinkClient(
      stateStore: SecurePairingStore(),
      protocolCodec: protocolCodec,
      appVersion: '0.1.0+1',
    );
    final speechSettingsStore = SpeechSettingsStore();
    final localeController = LocaleController();
    final speechSessionController = SpeechSessionController(
      speechEngine: MethodChannelSpeechEngine(),
      pairingClient: pairingClient,
      settingsStore: speechSettingsStore,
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
      speechSessionController: speechSessionController,
      mobileAutomationController: MobileAutomationController(
        protocolCodec: protocolCodec,
        pairingClient: pairingClient,
        speechSessionController: speechSessionController,
      ),
      localeController: localeController,
      ownedPairingClient: pairingClient,
    );
  }

  final String appVersion;
  final PairingScannerBuilder pairingScannerBuilder;
  final LocaleController localeController;
  final PairingController pairingController;
  final SpeechSessionController speechSessionController;
  final MobileAutomationController mobileAutomationController;
  final PairingClient? _ownedPairingClient;
  bool _disposed = false;

  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    speechSessionController.dispose();
    pairingController.dispose();
    localeController.dispose();
    final pairingClient = _ownedPairingClient;
    if (pairingClient != null) {
      await pairingClient.dispose();
    }
  }
}
