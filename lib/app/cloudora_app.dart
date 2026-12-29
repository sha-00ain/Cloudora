import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../domain/accounts/accounts_controller.dart';
import '../domain/auth/auth_gateway.dart';
import '../domain/backup/backup_models.dart';
import '../domain/backup/backup_platform.dart';
import '../data/io/external_launcher.dart';
import '../domain/chat/chat_gateway.dart';
import '../domain/feedback/feedback_models.dart';
import '../domain/links/remote_links.dart';
import '../features/onboarding/welcome_gate.dart';
import '../domain/gallery/media_scanner.dart';
import '../domain/privacy/privacy_gateway.dart';
import '../domain/profile/profile_gateway.dart';
import '../domain/security/passcode_service.dart';
import '../domain/chat/telegram_extras.dart';
import '../domain/security/security_gateway.dart';
import '../features/security/app_lock_gate.dart';
import '../features/backup/backup_hub.dart';
import '../features/files/drive_inbox.dart';
import '../features/auth/auth_controller.dart';
import '../features/auth/auth_flow.dart';
import '../features/calls/call_controller.dart';
import '../features/calls/call_host.dart';
import '../features/files/file_picker_port.dart';
import '../features/files/files_services.dart';
import '../features/files/share_intake.dart';
import '../data/io/screen_protection.dart';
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
    this.calls,
    this.privacyFactory,
    this.accounts,
    this.profileFactory,
    this.securityFactory,
    this.extrasFactory,
    this.passcode,
    this.mediaScanner,
    this.galleryPrefs,
    this.disposeGateway = true,
    this.backupStore,
    this.backupPlatform,
    this.driveInbox,
    this.backupHub,
    this.filePicker = const PlatformFilePicker(),
    this.shareIntake,
    this.settingsStore,
    this.links,
    this.feedback,
    this.launcher = const SystemLauncher(),
    super.key,
  });

  final AuthGateway gateway;
  final FilesServicesFactory? filesFactory;
  final ChatGatewayFactory? chatFactory;

  /// Voice calls; `null` when this edition or build has none.
  final CallController? calls;
  final PrivacyGatewayFactory? privacyFactory;
  final AccountsController? accounts;
  final ProfileGatewayFactory? profileFactory;
  final SecurityGatewayFactory? securityFactory;

  /// Quick replies, boosts, Stars, Business... (full edition).
  final TelegramExtrasFactory? extrasFactory;
  final PasscodeService? passcode;
  final MediaScanner? mediaScanner;
  final GalleryPrefs? galleryPrefs;

  /// False when an [AccountHost] closes the client itself.
  final bool disposeGateway;
  final BackupStore? backupStore;
  final BackupPlatform? backupPlatform;
  final DriveInbox? driveInbox;
  final BackupHub? backupHub;
  final FilePickerPort filePicker;
  final ShareIntake? shareIntake;
  final SettingsStore? settingsStore;
  final LinksService? links;
  final FeedbackSender? feedback;
  final ExternalLauncher launcher;

  @override
  State<CloudoraApp> createState() => _CloudoraAppState();
}

class _CloudoraAppState extends State<CloudoraApp> {
  /// Applies the chosen font family (null keeps the app's own font).
  ThemeData _font(ThemeData t) {
    // Power saving: switch the animated page transitions off.
    if (!_settings.flag('ps.smooth', fallback: true)) {
      t = t.copyWith(
        pageTransitionsTheme: PageTransitionsTheme(
          builders: {
            for (final p in TargetPlatform.values)
              p: const _InstantTransitions(),
          },
        ),
      );
    }
    final family = SettingsController.fontFamilies[_settings.fontFamily];
    if (family == null) return t;
    return t.copyWith(
      textTheme: t.textTheme.apply(fontFamily: family),
      primaryTextTheme: t.primaryTextTheme.apply(fontFamily: family),
    );
  }

  late final AuthController _auth = AuthController(widget.gateway);
  late final SettingsController _settings = SettingsController(
    store: widget.settingsStore,
    protection: const ScreenProtection(),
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
    if (widget.disposeGateway) unawaited(widget.gateway.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      auth: _auth,
      settings: _settings,
      filesFactory: widget.filesFactory,
      chatFactory: widget.chatFactory,
      calls: widget.calls,
      privacyFactory: widget.privacyFactory,
      accounts: widget.accounts,
      profileFactory: widget.profileFactory,
      securityFactory: widget.securityFactory,
      extrasFactory: widget.extrasFactory,
      passcode: widget.passcode,
      mediaScanner: widget.mediaScanner,
      galleryPrefs: widget.galleryPrefs,
      backupStore: widget.backupStore,
      backupPlatform: widget.backupPlatform,
      driveInbox: widget.driveInbox,
      backupHub: widget.backupHub,
      filePicker: widget.filePicker,
      shareIntake: widget.shareIntake,
      links: widget.links,
      feedback: widget.feedback,
      launcher: widget.launcher,
      child: ListenableBuilder(
        listenable: _settings,
        builder: (context, _) => MaterialApp(
          onGenerateTitle: (context) => AppEdition.current.title,
          debugShowCheckedModeBanner: false,
          theme: _font(
            CloudoraTheme.light(
              accent: _settings.accent,
              preset: _settings.themePreset,
            ),
          ),
          darkTheme: _font(
            CloudoraTheme.dark(
              amoled: _settings.amoled,
              accent: _settings.accent,
              preset: _settings.themePreset,
            ),
          ),
          highContrastTheme: CloudoraTheme.light(
            highContrast: true,
            accent: _settings.accent,
          ),
          highContrastDarkTheme: CloudoraTheme.dark(
            highContrast: true,
            amoled: _settings.amoled,
            accent: _settings.accent,
          ),
          builder: (context, child) {
            var content = child ?? const SizedBox.shrink();
            final backdrop = _settings.themePreset.backdrop;
            if (backdrop != null) {
              content = DecoratedBox(
                decoration: BoxDecoration(gradient: backdrop),
                child: content,
              );
            }
            final calls = widget.calls;
            if (calls != null) {
              content = CallHost(controller: calls, child: content);
            }
            final lock = widget.passcode;
            if (lock != null) {
              content = AppLockGate(service: lock, child: content);
            }
            if (_settings.textScale == 1) return content;
            // On top of the system setting, never instead of it.
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(
                textScaler: TextScaler.linear(
                  mq.textScaler.scale(1) * _settings.textScale,
                ),
              ),
              child: content,
            );
          },
          themeMode: _settings.themePreset.forcedMode ?? _settings.themeMode,
          locale: _settings.locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const WelcomeGate(child: AuthFlow()),
        ),
      ),
    );
  }
}

/// Page transition without animation, used when smooth transitions are off.
class _InstantTransitions extends PageTransitionsBuilder {
  const _InstantTransitions();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}
