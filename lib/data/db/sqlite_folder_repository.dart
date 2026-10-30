import 'package:sqlite3/sqlite3.dart';

import '../../domain/index/entry_names.dart';
import '../../domain/index/index_exceptions.dart';
import '../../domain/index/index_models.dart';
import '../../domain/index/index_repositories.dart';
import 'cloudora_database.dart';

/// SQLite implementation of [FolderRepository].
///
/// Every operation here changes only local rows. No method can reach
/// Telegram, so folder removal can never delete a remote message.
class SqliteFolderRepository implements FolderRepository {
  SqliteFolderRepository(
    this._db, {
    IdGenerator? ids,
    Clock? clock,
  }) : _ids = ids ?? generateId,
       _clock = clock ?? DateTime.now;

  final CloudoraDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;

  Database get _raw => _db.raw;

  static const _columns = 'id, parent_id, name, created_at, updated_at';

  Folder _map(Row r) => Folder(
    id: r['id'] as String,
    parentId: r['parent_id'] as String?,
    name: r['name'] as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      r['created_at'] as int,
      isUtc: true,
    ),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(
      r['updated_at'] as int,
      isUtc: true,
    ),
  );

  int _now() => _clock().toUtc().millisecondsSinceEpoch;

  Folder _getSync(String id) {
    final rows = _raw.select(
      'SELECT $_columns FROM folders WHERE id = ?',
      [id],
    );
    if (rows.isEmpty) throw NotFoundException('Folder $id does not exist.');
    return _map(rows.first);
  }

  bool _siblingFolderExists(
    String? parentId,
    String name, {
    String? exceptId,
  }) {
    final rows = _raw.select(
      'SELECT 1 FROM folders '
      "WHERE IFNULL(parent_id, '') = ? AND name = ? COLLATE NOCASE "
      "AND id <> ?",
      [parentId ?? '', name, exceptId ?? ''],
    );
    return rows.isNotEmpty;
  }

  bool _siblingFileExists(String? folderId, String name) {
    final rows = _raw.select(
      'SELECT 1 FROM files '
      "WHERE IFNULL(folder_id, '') = ? AND name = ? COLLATE NOCASE "
      'AND trashed_at IS NULL',
      [folderId ?? '', name],
    );
    return rows.isNotEmpty;
  }

  void _requireParent(String? parentId) {
    if (parentId != null) _getSync(parentId);
  }

  @override
  Future<Folder?> get(String id) async {
    final rows = _raw.select(
      'SELECT $_columns FROM folders WHERE id = ?',
      [id],
    );
    return rows.isEmpty ? null : _map(rows.first);
  }

  @override
  Future<List<Folder>> children(String? parentId) async {
    final rows = _raw.select(
      'SELECT $_columns FROM folders '
      "WHERE IFNULL(parent_id, '') = ? ORDER BY name COLLATE NOCASE",
      [parentId ?? ''],
    );
    return rows.map(_map).toList(growable: false);
  }

  @override
  Future<List<Folder>> all() async {
    final result = <Folder>[];
    void walk(String? parent) {
      final rows = _raw.select(
        'SELECT $_columns FROM folders '
        "WHERE IFNULL(parent_id, '') = ? ORDER BY name COLLATE NOCASE",
        [parent ?? ''],
      );
      for (final row in rows) {
        final folder = _map(row);
        result.add(folder);
        walk(folder.id);
      }
    }

    walk(null);
    return result;
  }

  List<String>? _pathSync(String id) {
    final segments = <String>[];
    String? cursor = id;
    final seen = <String>{};
    while (cursor != null) {
      if (!seen.add(cursor)) return null; // corrupt cycle; never loop forever
      final rows = _raw.select(
        'SELECT parent_id, name FROM folders WHERE id = ?',
        [cursor],
      );
      if (rows.isEmpty) return null;
      segments.add(rows.first['name'] as String);
      cursor = rows.first['parent_id'] as String?;
    }
    return segments.reversed.toList(growable: false);
  }

  @override
  Future<List<String>?> pathOf(String id) async => _pathSync(id);

  @override
  Future<Folder> create({String? parentId, required String name}) async {
    final clean = validateEntryName(name);
    return _db.transaction(() {
      _requireParent(parentId);
      if (_siblingFolderExists(parentId, clean)) {
        throw NameConflictException('A folder named "$clean" already exists.');
      }
      final id = _ids();
      final now = _now();
      _raw.execute(
        'INSERT INTO folders(id, parent_id, name, created_at, updated_at) '
        'VALUES(?, ?, ?, ?, ?)',
        [id, parentId, clean, now, now],
      );
      return _getSync(id);
    });
  }

  @override
  Future<Folder> rename(String id, String newName) async {
    final clean = validateEntryName(newName);
    return _db.transaction(() {
      final folder = _getSync(id);
      if (_siblingFolderExists(folder.parentId, clean, exceptId: id)) {
        throw NameConflictException('A folder named "$clean" already exists.');
      }
      _raw.execute(
        'UPDATE folders SET name = ?, updated_at = ? WHERE id = ?',
        [clean, _now(), id],
      );
      return _getSync(id);
    });
  }

  @override
  Future<Folder> move(String id, {String? newParentId}) async {
    return _db.transaction(() {
      final folder = _getSync(id);
      _requireParent(newParentId);
      if (newParentId == id) {
        throw const InvalidMoveException('A folder cannot move into itself.');
      }
      // Walk up from the destination; meeting [id] means it is a descendant.
      String? cursor = newParentId;
      final seen = <String>{};
      while (cursor != null) {
        if (cursor == id) {
          throw const InvalidMoveException(
            'A folder cannot move into one of its own sub-folders.',
          );
        }
        if (!seen.add(cursor)) break;
        final rows = _raw.select(
          'SELECT parent_id FROM folders WHERE id = ?',
          [cursor],
        );
        cursor = rows.isEmpty ? null : rows.first['parent_id'] as String?;
      }
      if (_siblingFolderExists(newParentId, folder.name, exceptId: id)) {
        throw NameConflictException(
          'A folder named "${folder.name}" already exists there.',
        );
      }
      _raw.execute(
        'UPDATE folders SET parent_id = ?, updated_at = ? WHERE id = ?',
        [newParentId, _now(), id],
      );
      return _getSync(id);
    });
  }

  @override
  Future<void> remove(String id, {required FolderRemoval mode}) async {
    _db.transaction(() {
      final folder = _getSync(id);
      switch (mode) {
        case FolderRemoval.moveContentsUp:
          _moveContentsUp(folder);
        case FolderRemoval.trashContents:
          _trashContents(folder);
      }
    });
  }

  void _moveContentsUp(Folder folder) {
    final parent = folder.parentId;
    final subfolders = _raw.select(
      'SELECT id, name FROM folders WHERE parent_id = ?',
      [folder.id],
    );
    for (final row in subfolders) {
      final name = uniqueName(
        row['name'] as String,
        (c) => _siblingFolderExists(parent, c, exceptId: folder.id),
      );
      _raw.execute(
        'UPDATE folders SET parent_id = ?, name = ?, updated_at = ? '
        'WHERE id = ?',
        [parent, name, _now(), row['id']],
      );
    }
    final files = _raw.select(
      'SELECT id, name, trashed_at FROM files WHERE folder_id = ?',
      [folder.id],
    );
    for (final row in files) {
      final trashed = row['trashed_at'] != null;
      final name = trashed
          ? row['name'] as String
          : uniqueName(
              row['name'] as String,
              (c) => _siblingFileExists(parent, c),
            );
      _raw.execute(
        'UPDATE files SET folder_id = ?, name = ?, updated_at = ? '
        'WHERE id = ?',
        [parent, name, _now(), row['id']],
      );
    }
    _raw.execute('DELETE FROM folders WHERE id = ?', [folder.id]);
  }

  void _trashContents(Folder folder) {
    // Folder ids of the subtree, deepest first so children are deleted before
    // their parents (foreign keys forbid orphaning).
    final rows = _raw.select(
      '''
WITH RECURSIVE sub(id, depth) AS (
  SELECT ?, 0
  UNION ALL
  SELECT f.id, sub.depth + 1 FROM folders f JOIN sub ON f.parent_id = sub.id
)
SELECT id FROM sub ORDER BY depth DESC''',
      [folder.id],
    );
    final now = _now();
    for (final row in rows) {
      final fid = row['id'] as String;
      _raw.execute(
        'UPDATE files SET trashed_from_folder_id = folder_id, '
        'trashed_at = ?, updated_at = ?, folder_id = NULL '
        'WHERE folder_id = ? AND trashed_at IS NULL',
        [now, now, fid],
      );
      // Files already in the trash keep their record but lose the reference.
      _raw.execute(
        'UPDATE files SET folder_id = NULL WHERE folder_id = ?',
        [fid],
      );
      _raw.execute('DELETE FROM folders WHERE id = ?', [fid]);
    }
  }

  @override
  Future<String?> ensurePath(List<String> segments) async {
    final clean = segments.map(validateEntryName).toList();
    return _db.transaction(() {
      String? parent;
      for (final name in clean) {
        final rows = _raw.select(
          'SELECT id FROM folders '
          "WHERE IFNULL(parent_id, '') = ? AND name = ? COLLATE NOCASE",
          [parent ?? '', name],
        );
        if (rows.isNotEmpty) {
          parent = rows.first['id'] as String;
        } else {
          final id = _ids();
          final now = _now();
          _raw.execute(
            'INSERT INTO folders(id, parent_id, name, created_at, updated_at) '
            'VALUES(?, ?, ?, ?, ?)',
            [id, parent, name, now, now],
          );
          parent = id;
        }
      }
      return parent;
    });
  }
}
