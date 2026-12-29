import 'package:cloudora/data/db/cloudora_database.dart';
import 'package:cloudora/data/db/sqlite_file_repository.dart';
import 'package:cloudora/data/db/sqlite_folder_repository.dart';
import 'package:cloudora/domain/index/index_models.dart';

/// In-memory index with deterministic ids and clock.
class IndexHarness {
  IndexHarness() : db = CloudoraDatabase.inMemory() {
    folders = SqliteFolderRepository(db, ids: nextId, clock: nextTime);
    files = SqliteFileRepository(db, ids: nextId, clock: nextTime);
  }

  final CloudoraDatabase db;
  late final SqliteFolderRepository folders;
  late final SqliteFileRepository files;

  int _n = 0;
  int _t = 0;

  /// Deterministic ids/clock, shared by every repository built on this harness.
  String nextId() => 'id${++_n}';
  DateTime nextTime() => DateTime.utc(2026).add(Duration(seconds: ++_t));

  static const int chatId = -1001;

  Future<FileRecord> addFile(
    String name, {
    String? folderId,
    int? message,
    int size = 10,
    String mime = 'application/octet-stream',
  }) {
    final m = message ?? (_n + 1000);
    return files.insert(
      NewFile(
        folderId: folderId,
        name: name,
        size: size,
        mimeType: mime,
        remote: RemoteKey(chatId, m),
        remoteUniqueId: 'u$m',
      ),
    );
  }

  void dispose() => db.close();
}

RemoteFile remoteFile(
  int message, {
  String name = 'a.txt',
  String caption = '',
  int size = 10,
  String? uniqueId,
  int chatId = IndexHarness.chatId,
}) => RemoteFile(
  key: RemoteKey(chatId, message),
  uniqueId: uniqueId ?? 'u$message',
  fileName: name,
  size: size,
  mimeType: 'application/octet-stream',
  caption: caption,
  date: DateTime.utc(2026),
);
