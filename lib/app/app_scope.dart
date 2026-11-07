import 'package:flutter/widgets.dart';

import '../domain/backup/backup_models.dart';
import '../domain/backup/backup_platform.dart';
import '../domain/chat/chat_gateway.dart';
import '../features/files/drive_inbox.dart';
import '../features/auth/auth_controller.dart';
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
    this.backupStore,
    this.backupPlatform,
    this.driveInbox,
    this.filePicker = const PlatformFilePicker(),
    this.shareIntake,
    super.key,
  });

  final AuthController auth;
  final SettingsController settings;

  /// Builds the file services after sign-in. `null` -> Files tab placeholder.
  final FilesServicesFactory? filesFactory;

  /// Builds the chat client (full edition only); `null` -> no Chats tab.
  final ChatGatewayFactory? chatFactory;

  /// Auto-backup storage and platform hooks; `null` hides the feature.
  final BackupStore? backupStore;
  final BackupPlatform? backupPlatform;

  /// Chat -> Drive hand-over (full edition); `null` hides "Save to Drive".
  final DriveInbox? driveInbox;
  final FilePickerPort filePicker;

  /// Android share sheet; `null` elsewhere.
  final ShareIntake? shareIntake;

  static AppScope of(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope missing above this context');
    return scope!;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      auth != oldWidget.auth || settings != oldWidget.settings;
}
