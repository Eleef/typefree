import 'package:flutter/material.dart';
import 'package:mobile/features/pairing/pairing_screen.dart';
import 'package:mobile/features/settings/mobile_settings_screen.dart';
import 'package:mobile/features/speech_input/speech_input_screen.dart';

import 'dependencies.dart';

abstract final class AppRoutes {
  static const home = '/';
  static const pairing = '/pairing';
  static const settings = '/settings';
}

Map<String, WidgetBuilder> buildAppRoutes(AppDependencies dependencies) {
  return <String, WidgetBuilder>{
    AppRoutes.home: (_) => SpeechInputScreen(dependencies: dependencies),
    AppRoutes.pairing: (_) => PairingScreen(dependencies: dependencies),
    AppRoutes.settings: (_) => MobileSettingsScreen(dependencies: dependencies),
  };
}
