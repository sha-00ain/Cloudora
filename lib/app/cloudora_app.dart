import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../domain/auth/auth_gateway.dart';
import '../features/auth/auth_controller.dart';
import '../features/auth/auth_flow.dart';
import '../features/settings/settings_controller.dart';
import '../l10n/app_localizations.dart';
import 'app_scope.dart';
import 'theme/cloudora_theme.dart';

/// Application root. Owns the controllers and starts the Telegram client.
class CloudoraApp extends StatefulWidget {
  const CloudoraApp({required this.gateway, super.key});

  final AuthGateway gateway;

  @override
  State<CloudoraApp> createState() => _CloudoraAppState();
}

class _CloudoraAppState extends State<CloudoraApp> {
  late final AuthController _auth = AuthController(widget.gateway);
  final SettingsController _settings = SettingsController();

  @override
  void initState() {
    super.initState();
    unawaited(_auth.start());
  }

  @override
  void dispose() {
    _auth.dispose();
    _settings.dispose();
    unawaited(widget.gateway.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      auth: _auth,
      settings: _settings,
      child: ListenableBuilder(
        listenable: _settings,
        builder: (context, _) => MaterialApp(
          onGenerateTitle: (context) => AppLocalizations.of(context).appName,
          debugShowCheckedModeBanner: false,
          theme: CloudoraTheme.light(),
          darkTheme: CloudoraTheme.dark(),
          themeMode: _settings.themeMode,
          locale: _settings.locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const AuthFlow(),
        ),
      ),
    );
  }
}
