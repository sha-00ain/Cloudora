import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';

import '../../domain/backup/backup_platform.dart';

/// Android: camera and screenshot folders plus a runtime permission through
/// `MainActivity`. Windows: only the folder chooser.
class PlatformBackup implements BackupPlatform {
  const PlatformBackup();

  static const _channel = MethodChannel('cloudora/backup');

  @override
  Future<List<BackupPreset>> presets() async {
    if (!Platform.isAndroid) return const [];
    const candidates = [
      BackupPreset('camera', '/storage/emulated/0/DCIM'),
      BackupPreset('pictures', '/storage/emulated/0/Pictures'),
    ];
    return [
      for (final p in candidates)
        if (await Directory(p.path).exists()) p,
    ];
  }

  @override
  Future<bool> requestMediaAccess() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _channel.invokeMethod<bool>('requestMediaAccess') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<String?> pickFolder() => FilePicker.platform.getDirectoryPath();
}
