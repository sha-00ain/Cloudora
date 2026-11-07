import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../domain/auth/auth_gateway.dart';
import '../domain/backup/backup_models.dart';
import '../domain/backup/backup_platform.dart';
import '../domain/chat/chat_gateway.dart';
import '../features/files/drive_inbox.dart';
import '../features/auth/auth_controller.dart';
import '../features/auth/auth_flow.dart';
import '../features/files/file_picker_port.dart';
import '../features/files/files_services.dart';
import '../features/files/share_intake.dart';
import '../features/settings/settings_controller.dart';
import '../features/settings/settings_store.dart';
import '../l10n/app_localizations.dart';
import 'app_edition.dart';
import 'app_scope.dart';
import 'theme/cloudora_theme.dart';

/// Application root. Owns the controllers and starts the Telegram client.
class CloudoraApp extends StatefulWidget {
  const CloudoraApp({
    required this.gateway,
    this.filesFactory,
    this.chatFactory,
    this.backupStore,
    this.backupPlatform,
    this.driveInbox,
    this.filePicker = const PlatformFilePicker(),
    this.shareIntake,
    this.settingsStore,
    super.key,
  });

  final AuthGateway gateway;
  final FilesServicesFactory? filesFactory;
  final ChatGatewayFactory? chatFactory;
  final BackupStore? backupStore;
  final BackupPlatform? backupPlatform;
  final DriveInbox? driveInbox;
  final FilePickerPort filePicker;
  final ShareIntake? shareIntake;
  final SettingsStore? settingsStore;

  @override
  State<CloudoraApp> createState() => _CloudoraAppState();
}

class _CloudoraAppState extends State<CloudoraApp> {
  late final AuthController _auth = AuthController(widget.gateway);
  late final SettingsController _settings = SettingsController(
    store: widget.settingsStore,
  );

  @override
  void initState() {
    super.initState();
    unawaited(_auth.start());
    unawaited(_settings.load());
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
      filesFactory: widget.filesFactory,
      chatFactory: widget.chatFactory,
      backupStore: widget.backupStore,
      backupPlatform: widget.backupPlatform,
      driveInbox: widget.driveInbox,
      filePicker: widget.filePicker,
      shareIntake: widget.shareIntake,
      child: ListenableBuilder(
        listenable: _settings,
        builder: (context, _) => MaterialApp(
          onGenerateTitle: (context) => AppEdition.current.title,
          debugShowCheckedModeBanner: false,
          theme: CloudoraTheme.light(),
          darkTheme: CloudoraTheme.dark(),
          highContrastTheme: CloudoraTheme.light(highContrast: true),
          highContrastDarkTheme: CloudoraTheme.dark(highContrast: true),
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
