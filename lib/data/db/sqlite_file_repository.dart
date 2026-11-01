import 'package:sqlite3/sqlite3.dart';

import '../../domain/index/entry_names.dart';
import '../../domain/index/file_categories.dart';
import '../../domain/index/file_query.dart';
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
      'trashed_at, trashed_from_folder_id, starred, last_opened_at';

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
    starred: (r['starred'] as int) != 0,
    lastOpenedAt: r['last_opened_at'] == null
        ? null
        : _time(r['last_opened_at'] as int),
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

  // ------------------------------------------------------------ query

  static const _bs = '\\';

  /// LIKE pattern matching [text] literally (`%`, `_` and `\` escaped).
  static String _like(String text) {
    final escaped = text
        .replaceAll(_bs, '$_bs$_bs')
        .replaceAll('%', '$_bs%')
        .replaceAll('_', '${_bs}_');
    return '%$escaped%';
  }

  /// SQL condition for a category, built from the same lists as [categoryOf].
  static String _categorySql(FileCategory c, List<Object?> args) {
    if (c == FileCategory.other) {
      final parts = <String>[];
      for (final cat in FileCategory.values) {
        if (cat == FileCategory.other) continue;
        parts.add(_categorySql(cat, args));
      }
      return 'NOT (${parts.join(' OR ')})';
    }
    final exts = categoryExtensions[c]!;
    final extSql = exts.map((_) => "lower(name) LIKE ? ESCAPE '\\'").join(' OR ');
    for (final e in exts) {
      args.add('%.$e');
    }
    final mimePrefix = switch (c) {
      FileCategory.image => 'image/',
      FileCategory.video => 'video/',
      FileCategory.audio => 'audio/',
      _ => null,
    };
    if (mimePrefix != null) {
      args.insert(args.length - exts.length, '$mimePrefix%');
      return "(lower(mime_type) LIKE ? OR $extSql)";
    }
    if (c == FileCategory.document) {
      args.insert(args.length - exts.length, 'text/%');
      args.insert(args.length - exts.length, 'application/pdf');
      return "(lower(mime_type) LIKE ? OR lower(mime_type) = ? OR $extSql)";
    }
    if (c == FileCategory.archive) {
      args.insert(args.length - exts.length, 'application/zip');
      args.insert(args.length - exts.length, '%compressed%');
      return "(lower(mime_type) = ? OR lower(mime_type) LIKE ? OR $extSql)";
    }
    return '($extSql)';
  }

  ({String where, List<Object?> args}) _where(FileQuery q) {
    final where = <String>[];
    final args = <Object?>[];
    switch (q.trash) {
      case TrashScope.exclude:
        where.add('trashed_at IS NULL');
      case TrashScope.only:
        where.add('trashed_at IS NOT NULL');
      case TrashScope.include:
        break;
    }
    if (!q.anyFolder) {
      where.add("IFNULL(folder_id, '') = ?");
      args.add(q.folderId ?? '');
    }
    if (q.text.trim().isNotEmpty) {
      final like = _like(q.text.trim());
      where.add(
        "(name LIKE ? ESCAPE '\\' OR EXISTS (SELECT 1 FROM file_tags ft "
        'JOIN tags t ON t.id = ft.tag_id WHERE ft.file_id = files.id '
        "AND t.name LIKE ? ESCAPE '\\'))",
      );
      args
        ..add(like)
        ..add(like);
    }
    if (q.category != null) where.add(_categorySql(q.category!, args));
    if (q.starredOnly) where.add('starred = 1');
    if (q.tagId != null) {
      where.add(
        'EXISTS (SELECT 1 FROM file_tags ft WHERE ft.file_id = files.id '
        'AND ft.tag_id = ?)',
      );
      args.add(q.tagId);
    }
    if (q.state != null) {
      where.add('state = ?');
      args.add(q.state == FileState.missing ? 'missing' : 'present');
    }
    if (q.addedSince != null) {
      where.add('created_at >= ?');
      args.add(q.addedSince!.toUtc().millisecondsSinceEpoch);
    }
    if (q.recentSince != null) {
      where.add('MAX(created_at, IFNULL(last_opened_at, 0)) >= ?');
      args.add(q.recentSince!.toUtc().millisecondsSinceEpoch);
    }
    if (q.minSize != null) {
      where.add('size >= ?');
      args.add(q.minSize);
    }
    if (q.downloadedOnly) {
      where.add(
        'EXISTS (SELECT 1 FROM transfers tr WHERE tr.file_id = files.id '
        "AND tr.kind = 'download' AND tr.state = 'succeeded')",
      );
    }
    return (
      where: where.isEmpty ? '1 = 1' : where.join(' AND '),
      args: args,
    );
  }

  static String _order(FileQuery q) {
    final dir = q.descending ? 'DESC' : 'ASC';
    return switch (q.sort) {
      FileSort.name => 'name COLLATE NOCASE $dir, id',
      FileSort.size => 'size $dir, name COLLATE NOCASE, id',
      FileSort.added => 'created_at $dir, name COLLATE NOCASE, id',
      FileSort.type =>
        "lower(CASE WHEN instr(name, '.') > 0 "
            "THEN substr(name, length(rtrim(name, replace(name, '.', ''))) + 1) "
            "ELSE '' END) $dir, name COLLATE NOCASE, id",
      FileSort.recent =>
        'MAX(created_at, IFNULL(last_opened_at, 0), IFNULL(trashed_at, 0)) '
            '$dir, name COLLATE NOCASE, id',
    };
  }

  @override
  Future<List<FileRecord>> query(FileQuery q) async {
    final w = _where(q);
    final rows = _raw.select(
      'SELECT $_columns FROM files WHERE ${w.where} ORDER BY ${_order(q)} '
      'LIMIT ? OFFSET ?',
      [...w.args, q.limit, q.offset],
    );
    return rows.map(_map).toList(growable: false);
  }

  @override
  Future<int> count(FileQuery q) async {
    final w = _where(q);
    final rows = _raw.select(
      'SELECT COUNT(*) AS n FROM files WHERE ${w.where}',
      w.args,
    );
    return rows.first['n'] as int;
  }

  @override
  Future<FileRecord> setStarred(String id, bool starred) async {
    return _db.transaction(() {
      _getSync(id);
      _raw.execute('UPDATE files SET starred = ? WHERE id = ?', [
        starred ? 1 : 0,
        id,
      ]);
      return _getSync(id);
    });
  }

  @override
  Future<void> markOpened(String id) async {
    _db.transaction(() {
      _getSync(id);
      _raw.execute('UPDATE files SET last_opened_at = ? WHERE id = ?', [
        _now(),
        id,
      ]);
    });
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
