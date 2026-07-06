import 'dart:async';

import 'package:flutter/material.dart';

import '../core/control/mobile_control_server.dart';
import '../l10n/app_localizations.dart';
import 'dependencies.dart';
import 'router.dart';

class VoiceInputBridgeMobileApp extends StatefulWidget {
  const VoiceInputBridgeMobileApp({super.key, this.dependencies});

  final AppDependencies? dependencies;

  @override
  State<VoiceInputBridgeMobileApp> createState() =>
      _VoiceInputBridgeMobileAppState();
}

class _VoiceInputBridgeMobileAppState extends State<VoiceInputBridgeMobileApp> {
  late final AppDependencies _resolvedDependencies =
      widget.dependencies ?? AppDependencies.bootstrap();
  late final MobileControlServer _controlServer = MobileControlServer(
    controller: _resolvedDependencies.mobileAutomationController,
  );

  @override
  void initState() {
    super.initState();
    _controlServer.startIfEnabled();
    _resolvedDependencies.localeController.loadPreferredLocale();
    _resolvedDependencies.speechSessionController.updateLocale(
      _resolvedDependencies.localeController.value,
    );
    _resolvedDependencies.pairingController.updateLocale(
      _resolvedDependencies.localeController.value,
    );
  }

  @override
  void dispose() {
    unawaited(_controlServer.close());
    unawaited(_resolvedDependencies.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: _resolvedDependencies.localeController,
      builder: (context, locale, _) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF1A6A73),
              brightness: Brightness.light,
            ),
            scaffoldBackgroundColor: const Color(0xFFF4FBFB),
            useMaterial3: true,
          ),
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          initialRoute: AppRoutes.home,
          routes: buildAppRoutes(_resolvedDependencies),
        );
      },
    );
  }
}
