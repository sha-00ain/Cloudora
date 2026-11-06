import 'package:flutter/widgets.dart';

import '../domain/chat/chat_gateway.dart';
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
