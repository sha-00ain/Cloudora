import 'dart:convert';
import 'dart:io';

import '../../domain/backup/backup_models.dart';

/// Keeps the backup settings (JSON) and the list of already queued files
/// (one key per line, append-only) in two small files.
class FileBackupStore implements BackupStore {
  FileBackupStore(this.directory);

  final Directory directory;

  File get _config => File('${directory.path}/backup_config.json');
  File get _ledger => File('${directory.path}/backup_done.txt');

  @override
  Future<BackupConfig> loadConfig() async {
    try {
      if (!await _config.exists()) return const BackupConfig();
      return BackupConfig.fromJson(jsonDecode(await _config.readAsString()));
    } on Object {
      return const BackupConfig();
    }
  }

  @override
  Future<void> saveConfig(BackupConfig config) async {
    await directory.create(recursive: true);
    await _config.writeAsString(jsonEncode(config.toJson()), flush: true);
  }

  @override
  Future<Set<String>> loadDone() async {
    try {
      if (!await _ledger.exists()) return <String>{};
      final lines = await _ledger.readAsLines();
      return lines.where((l) => l.isNotEmpty).toSet();
    } on Object {
      return <String>{};
    }
  }

  @override
  Future<void> addDone(Iterable<String> keys) async {
    await directory.create(recursive: true);
    final text = keys.map((k) => '${k.replaceAll('\n', ' ')}\n').join();
    await _ledger.writeAsString(text, mode: FileMode.append, flush: true);
  }

  @override
  Future<void> clearDone() async {
    if (await _ledger.exists()) await _ledger.delete();
  }
}
