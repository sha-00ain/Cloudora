import 'dart:convert';
import 'dart:io';

/// Persists small user preferences. A port so tests need no disk.
abstract interface class SettingsStore {
  /// Never throws: unreadable or corrupt data yields an empty map.
  Future<Map<String, Object?>> load();

  /// Best effort; a failed write must not break the app.
  Future<void> save(Map<String, Object?> values);
}

/// JSON file in the per-user application-support folder. Holds only the theme
/// and language choice, never account data.
class FileSettingsStore implements SettingsStore {
  FileSettingsStore(this.path);
  final String path;

  @override
  Future<Map<String, Object?>> load() async {
    try {
      final text = await File(path).readAsString();
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) return decoded;
    } on Object {
      // Missing or corrupt: fall back to defaults.
    }
    return <String, Object?>{};
  }

  @override
  Future<void> save(Map<String, Object?> values) async {
    try {
      final file = File(path);
      await file.parent.create(recursive: true);
      final tmp = File('$path.tmp');
      await tmp.writeAsString(jsonEncode(values), flush: true);
      await tmp.rename(path);
    } on Object {
      // Preferences are a convenience.
    }
  }
}
