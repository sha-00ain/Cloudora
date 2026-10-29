import 'package:flutter/widgets.dart';

import '../features/auth/auth_controller.dart';
import '../features/settings/settings_controller.dart';

/// Hands the long-lived controllers to the widget tree. The controllers
/// themselves notify listeners; this widget never changes.
class AppScope extends InheritedWidget {
  const AppScope({
    required this.auth,
    required this.settings,
    required super.child,
    super.key,
  });

  final AuthController auth;
  final SettingsController settings;

  static AppScope of(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope missing above this context');
    return scope!;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      auth != oldWidget.auth || settings != oldWidget.settings;
}
