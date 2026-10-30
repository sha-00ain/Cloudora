import 'package:sqlite3/sqlite3.dart';

import '../../domain/index/entry_names.dart';
import '../../domain/index/index_exceptions.dart';
import '../../domain/index/index_models.dart';
import '../../domain/index/index_repositories.dart';
import 'cloudora_database.dart';

/// SQLite implementation of [FileRepository]. Local rows only: [forget]
/// removes the index entry, never the Telegram message.
class SqliteFileRepository implements FileRepository {
  SqliteFileRepository(
    this._db, {
    IdGenerator? ids,
    Clock? clock,
  }) : _ids = ids ?? generateId,
       _clock = clock ?? DateTime.now;

  final CloudoraDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;

  Database get _raw => _db.raw;

  static const _columns =
      'id, folder_id, name, size, mime_type, remote_chat_id, '
      'remote_message_id, remote_unique_id, state, created_at, updated_at, '
      'trashed_at, trashed_from_folder_id';

  static DateTime _time(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

  FileRecord _map(Row r) => FileRecord(
    id: r['id'] as String,
    folderId: r['folder_id'] as String?,
    name: r['name'] as String,
    size: r['size'] as int,
    mimeType: r['mime_type'] as String,
    remote: RemoteKey(
      r['remote_chat_id'] as int,
      r['remote_message_id'] as int,
    ),
    remoteUniqueId: r['remote_unique_id'] as String,
    state: (r['state'] as String) == 'missing'
        ? FileState.missing
        : FileState.present,
    createdAt: _time(r['created_at'] as int),
    updatedAt: _time(r['updated_at'] as int),
    trashedAt: r['trashed_at'] == null ? null : _time(r['trashed_at'] as int),
  );

  int _now() => _clock().toUtc().millisecondsSinceEpoch;

  FileRecord _getSync(String id) {
    final rows = _raw.select('SELECT $_columns FROM files WHERE id = ?', [id]);
    if (rows.isEmpty) throw NotFoundException('File $id does not exist.');
    return _map(rows.first);
  }

  void _requireFolder(String? folderId) {
    if (folderId == null) return;
    final rows = _raw.select('SELECT 1 FROM folders WHERE id = ?', [folderId]);
    if (rows.isEmpty) {
      throw NotFoundException('Folder $folderId does not exist.');
    }
  }

  bool _nameTaken(String? folderId, String name, {String? exceptId}) {
    final rows = _raw.select(
      'SELECT 1 FROM files '
      "WHERE IFNULL(folder_id, '') = ? AND name = ? COLLATE NOCASE "
      "AND trashed_at IS NULL AND id <> ?",
      [folderId ?? '', name, exceptId ?? ''],
    );
    return rows.isNotEmpty;
  }

  @override
  Future<FileRecord?> get(String id) async {
    final rows = _raw.select('SELECT $_columns FROM files WHERE id = ?', [id]);
    return rows.isEmpty ? null : _map(rows.first);
  }

  @override
  Future<FileRecord?> byRemote(RemoteKey key) async {
    final rows = _raw.select(
      'SELECT $_columns FROM files '
      'WHERE remote_chat_id = ? AND remote_message_id = ?',
      [key.chatId, key.messageId],
    );
    return rows.isEmpty ? null : _map(rows.first);
  }

  @override
  Future<List<FileRecord>> list(
    String? folderId, {
    bool trashed = false,
  }) async {
    final rows = trashed
        ? _raw.select(
            'SELECT $_columns FROM files WHERE trashed_at IS NOT NULL '
            'ORDER BY name COLLATE NOCASE',
          )
        : _raw.select(
            'SELECT $_columns FROM files '
            "WHERE IFNULL(folder_id, '') = ? AND trashed_at IS NULL "
            'ORDER BY name COLLATE NOCASE',
            [folderId ?? ''],
          );
    return rows.map(_map).toList(growable: false);
  }

  @override
  Future<List<FileRecord>> all() async {
    final rows = _raw.select(
      'SELECT $_columns FROM files ORDER BY name COLLATE NOCASE, id',
    );
    return rows.map(_map).toList(growable: false);
  }

  @override
  Future<FileRecord> insert(NewFile file) async {
    final name = validateEntryName(file.name);
    return _db.transaction(() {
      _requireFolder(file.folderId);
      if (_nameTaken(file.folderId, name)) {
        throw NameConflictException('A file named "$name" already exists.');
      }
      final id = _ids();
      final now = _now();
      _raw.execute(
        'INSERT INTO files(id, folder_id, name, size, mime_type, '
        'remote_chat_id, remote_message_id, remote_unique_id, state, '
        'created_at, updated_at) '
        "VALUES(?, ?, ?, ?, ?, ?, ?, ?, 'present', ?, ?)",
        [
          id,
          file.folderId,
          name,
          file.size,
          file.mimeType,
          file.remote.chatId,
          file.remote.messageId,
          file.remoteUniqueId,
          now,
          now,
        ],
      );
      return _getSync(id);
    });
  }

  @override
  Future<FileRecord> rename(String id, String newName) async {
    final name = validateEntryName(newName);
    return _db.transaction(() {
      final file = _getSync(id);
      if (!file.isTrashed && _nameTaken(file.folderId, name, exceptId: id)) {
        throw NameConflictException('A file named "$name" already exists.');
      }
      _raw.execute(
        'UPDATE files SET name = ?, updated_at = ? WHERE id = ?',
        [name, _now(), id],
      );
      return _getSync(id);
    });
  }

  @override
  Future<FileRecord> move(String id, {String? folderId}) async {
    return _db.transaction(() {
      final file = _getSync(id);
      _requireFolder(folderId);
      if (!file.isTrashed && _nameTaken(folderId, file.name, exceptId: id)) {
        throw NameConflictException(
          'A file named "${file.name}" already exists there.',
        );
      }
      _raw.execute(
        'UPDATE files SET folder_id = ?, updated_at = ? WHERE id = ?',
        [folderId, _now(), id],
      );
      return _getSync(id);
    });
  }

  @override
  Future<FileRecord> setState(String id, FileState state) async {
    return _db.transaction(() {
      _getSync(id);
      _raw.execute(
        'UPDATE files SET state = ?, updated_at = ? WHERE id = ?',
        [state == FileState.missing ? 'missing' : 'present', _now(), id],
      );
      return _getSync(id);
    });
  }

  @override
  Future<FileRecord> updateRemoteMetadata(
    String id, {
    required int size,
    required String mimeType,
    required String remoteUniqueId,
  }) async {
    return _db.transaction(() {
      _getSync(id);
      _raw.execute(
        'UPDATE files SET size = ?, mime_type = ?, remote_unique_id = ?, '
        'updated_at = ? WHERE id = ?',
        [size, mimeType, remoteUniqueId, _now(), id],
      );
      return _getSync(id);
    });
  }

  @override
  Future<FileRecord> trash(String id) async {
    return _db.transaction(() {
      final file = _getSync(id);
      if (file.isTrashed) return file;
      final now = _now();
      _raw.execute(
        'UPDATE files SET trashed_at = ?, trashed_from_folder_id = folder_id, '
        'updated_at = ? WHERE id = ?',
        [now, now, id],
      );
      return _getSync(id);
    });
  }

  @override
  Future<FileRecord> restore(String id) async {
    return _db.transaction(() {
      final file = _getSync(id);
      if (!file.isTrashed) return file;
      final fromRows = _raw.select(
        'SELECT trashed_from_folder_id AS f FROM files WHERE id = ?',
        [id],
      );
      final from = fromRows.first['f'] as String?;
      var target = file.folderId ?? from;
      if (target != null) {
        final exists = _raw.select(
          'SELECT 1 FROM folders WHERE id = ?',
          [target],
        );
        if (exists.isEmpty) target = null;
      }
      final name = uniqueName(
        file.name,
        (c) => _nameTaken(target, c, exceptId: id),
      );
      _raw.execute(
        'UPDATE files SET trashed_at = NULL, trashed_from_folder_id = NULL, '
        'folder_id = ?, name = ?, updated_at = ? WHERE id = ?',
        [target, name, _now(), id],
      );
      return _getSync(id);
    });
  }

  @override
  Future<void> forget(String id) async {
    _db.transaction(() {
      _getSync(id);
      _raw.execute('DELETE FROM files WHERE id = ?', [id]);
    });
  }
}
