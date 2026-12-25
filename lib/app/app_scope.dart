import 'package:flutter/widgets.dart';

import '../domain/accounts/accounts_controller.dart';
import '../domain/backup/backup_models.dart';
import '../domain/backup/backup_platform.dart';
import '../data/io/external_launcher.dart';
import '../domain/chat/chat_gateway.dart';
import '../domain/feedback/feedback_models.dart';
import '../domain/links/remote_links.dart';
import '../domain/gallery/media_scanner.dart';
import '../domain/privacy/privacy_gateway.dart';
import '../domain/profile/profile_gateway.dart';
import '../domain/security/passcode_service.dart';
import '../domain/chat/telegram_extras.dart';
import '../domain/security/security_gateway.dart';
import '../features/backup/backup_hub.dart';
import '../features/files/drive_inbox.dart';
import '../features/auth/auth_controller.dart';
import '../features/calls/call_controller.dart';
import '../features/files/file_picker_port.dart';
import '../features/files/files_services.dart';
import '../features/files/share_intake.dart';
import '../features/settings/settings_controller.dart';

/// Hands the long-lived controllers to the widget tree. The controllers
/// themselves notify listeners; this widget never changes.
class AppScope extends InheritedWidget {
  const AppScope({
    required this.auth,
    required this.settings,
    required super.child,
    this.filesFactory,
    this.chatFactory,
    this.privacyFactory,
    this.accounts,
    this.profileFactory,
    this.securityFactory,
    this.extrasFactory,
    this.calls,
    this.passcode,
    this.mediaScanner,
    this.galleryPrefs,
    this.backupStore,
    this.backupPlatform,
    this.driveInbox,
    this.backupHub,
    this.filePicker = const PlatformFilePicker(),
    this.shareIntake,
    this.links,
    this.feedback,
    this.launcher = const SystemLauncher(),
    super.key,
  });

  final AuthController auth;
  final SettingsController settings;

  /// Builds the file services after sign-in. `null` -> Files tab placeholder.
  final FilesServicesFactory? filesFactory;

  /// Builds the chat client (full edition only); `null` -> no Chats tab.
  final ChatGatewayFactory? chatFactory;

  /// Builds the Telegram privacy settings client; `null` hides the page.
  final PrivacyGatewayFactory? privacyFactory;

  /// Account list and switching; `null` hides the account switcher.
  final AccountsController? accounts;

  /// Edits the user's Telegram profile; `null` hides editing.
  final ProfileGatewayFactory? profileFactory;

  /// Devices, blocked users and two-step verification.
  final SecurityGatewayFactory? securityFactory;

  /// Quick replies, boosts, Stars, Business... (full edition); `null` hides them.
  final TelegramExtrasFactory? extrasFactory;

  /// Voice calls (full edition, engine present); `null` hides the call button.
  final CallController? calls;

  /// App lock; `null` hides the passcode option.
  final PasscodeService? passcode;

  /// Device photo/video access for the Gallery tab; `null` hides the tab.
  final MediaScanner? mediaScanner;
  final GalleryPrefs? galleryPrefs;

  /// Auto-backup storage and platform hooks; `null` hides the feature.
  final BackupStore? backupStore;
  final BackupPlatform? backupPlatform;

  /// Chat -> Drive hand-over (full edition); `null` hides "Save to Drive".
  final DriveInbox? driveInbox;

  /// Gives Settings access to the backup runner (null in tests).
  final BackupHub? backupHub;
  final FilePickerPort filePicker;

  /// Android share sheet; `null` elsewhere.
  final ShareIntake? shareIntake;

  /// The Get In Touch and Support links (central, see docs/CENTRAL_LINKS.md);
  /// `null` -> the compiled-in defaults.
  final LinksService? links;

  /// Sends feedback to AUS; `null` hides the Feedback entry.
  final FeedbackSender? feedback;

  /// Opens links in the default browser.
  final ExternalLauncher launcher;

  /// Like [of], but null when there is no scope (small widget tests, previews).
  static AppScope? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>();

  static AppScope of(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope missing above this context');
    return scope!;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      auth != oldWidget.auth || settings != oldWidget.settings;
}
