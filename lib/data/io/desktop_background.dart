import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher, Size;

import 'package:flutter/foundation.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

/// Windows: keeps Cloudora (and so automatic backup) running after the window
/// is closed, with a tray icon to open or quit it, and can start with Windows.
class DesktopBackground extends ChangeNotifier
    with TrayListener, WindowListener {
  DesktopBackground._();

  static final DesktopBackground instance = DesktopBackground._();

  static bool get supported => Platform.isWindows;

  bool _tray = false;
  bool _startup = false;
  bool _ready = false;
  File? _file;

  /// Closing the window hides it to the tray instead of quitting.
  bool get tray => _tray;

  /// Start Cloudora (hidden in the tray) when Windows starts.
  bool get startup => _startup;

  Future<void> init({
    bool background = false,
    String openLabel = 'Open Cloudora',
    String quitLabel = 'Quit',
  }) async {
    if (!supported || _ready) return;
    _ready = true;
    try {
      _file = File(
        p.join((await getApplicationSupportDirectory()).path, 'desktop.json'),
      );
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString());
        if (j is Map) {
          _tray = j['tray'] == true;
          _startup = j['startup'] == true;
        }
      }
      await windowManager.ensureInitialized();
      await _fitWindow();
      windowManager.addListener(this);
      trayManager.addListener(this);
      await trayManager.setIcon('assets/icon/tray.ico');
      await trayManager.setToolTip('Cloudora');
      await trayManager.setContextMenu(
        Menu(
          items: [
            MenuItem(key: 'show', label: openLabel),
            MenuItem.separator(),
            MenuItem(key: 'quit', label: quitLabel),
          ],
        ),
      );
      await windowManager.setPreventClose(true);
      launchAtStartup.setup(
        appName: 'Cloudora',
        appPath: Platform.resolvedExecutable,
        args: const ['--background'],
      );
      // Started by Windows: stay in the tray until the person opens the app.
      if (background && _startup && _tray) {
        await windowManager.hide();
      }
    } on Object {
      // Without the tray the app simply closes like any other window.
      _ready = false;
    }
  }

  /// First open: a comfortable size that always fits the screen (never under
  /// the taskbar), centred, with a sensible minimum so the layout never breaks.
  Future<void> _fitWindow() async {
    try {
      final display = PlatformDispatcher.instance.displays.first;
      final ratio = display.devicePixelRatio;
      final screenW = display.size.width / ratio;
      final screenH = display.size.height / ratio;
      final width = (screenW * 0.8).clamp(420.0, 1100.0);
      final height = (screenH * 0.8).clamp(560.0, 780.0);
      await windowManager.setMinimumSize(const Size(360, 520));
      await windowManager.setSize(Size(width, height));
      await windowManager.center();
    } on Object {
      // Keep the system default size.
    }
  }

  Future<void> _save() async {
    try {
      await _file?.writeAsString(
        jsonEncode({'tray': _tray, 'startup': _startup}),
      );
    } on Object {
      // The choice lasts until the app is closed.
    }
  }

  Future<void> setTray(bool on) async {
    _tray = on;
    if (!on && _startup) await setStartup(false);
    await _save();
    notifyListeners();
  }

  Future<void> setStartup(bool on) async {
    try {
      if (on) {
        await launchAtStartup.enable();
        _tray = true;
      } else {
        await launchAtStartup.disable();
      }
      _startup = on;
    } on Object {
      // Not allowed on this PC.
    }
    await _save();
    notifyListeners();
  }

  Future<void> _show() async {
    await windowManager.show();
    await windowManager.focus();
  }

  @override
  void onWindowClose() {
    if (_tray) {
      unawaited(windowManager.hide());
    } else {
      unawaited(windowManager.destroy());
    }
  }

  @override
  void onTrayIconMouseDown() => unawaited(_show());

  @override
  void onTrayIconRightMouseDown() => unawaited(trayManager.popUpContextMenu());

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show':
        unawaited(_show());
      case 'quit':
        unawaited(windowManager.destroy());
    }
  }
}
