import 'package:sqlite3/sqlite3.dart';

import '../../domain/index/index_exceptions.dart';
import '../../domain/index/index_repositories.dart';
import '../../domain/index/tags.dart';
import 'cloudora_database.dart';

/// SQLite implementation of [TagRepository]. Tags are local only.
class SqliteTagRepository implements TagRepository {
  SqliteTagRepository(this._db, {IdGenerator? ids, Clock? clock})
    : _ids = ids ?? generateId,
      _clock = clock ?? DateTime.now;

  final CloudoraDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;

  Database get _raw => _db.raw;

  // Counts only live (non-trashed) files.
  static const _selectWithCount = '''
SELECT t.id AS id, t.name AS name,
  (SELECT COUNT(*) FROM file_tags ft JOIN files f ON f.id = ft.file_id
   WHERE ft.tag_id = t.id AND f.trashed_at IS NULL) AS n
FROM tags t''';

  static Tag _map(Row r) => Tag(
    id: r['id'] as String,
    name: r['name'] as String,
    fileCount: r['n'] as int,
  );

  Tag _getSync(String id) {
    final rows = _raw.select('$_selectWithCount WHERE t.id = ?', [id]);
    if (rows.isEmpty) throw NotFoundException('Tag $id not found.');
    return _map(rows.first);
  }

  @override
  Future<List<Tag>> all() async {
    final rows = _raw.select(
      '$_selectWithCount ORDER BY t.name COLLATE NOCASE',
    );
    return rows.map(_map).toList(growable: false);
  }

  @override
  Future<Tag> ensure(String name) async {
    final clean = validateTagName(name);
    return _db.transaction(() {
      final found = _raw.select(
        '$_selectWithCount WHERE t.name = ? COLLATE NOCASE',
        [clean],
      );
      if (found.isNotEmpty) return _map(found.first);
      final id = _ids();
      _raw.execute('INSERT INTO tags (id, name, created_at) VALUES (?, ?, ?)', [
        id,
        clean,
        _clock().toUtc().millisecondsSinceEpoch,
      ]);
      return _getSync(id);
    });
  }

  @override
  Future<Tag> rename(String id, String newName) async {
    final clean = validateTagName(newName);
    return _db.transaction(() {
      _getSync(id);
      final clash = _raw.select(
        'SELECT 1 FROM tags WHERE name = ? COLLATE NOCASE AND id <> ?',
        [clean, id],
      );
      if (clash.isNotEmpty) {
        throw NameConflictException('Tag "$clean" already exists.');
      }
      _raw.execute('UPDATE tags SET name = ? WHERE id = ?', [clean, id]);
      return _getSync(id);
    });
  }

  @override
  Future<void> delete(String id) async {
    _db.transaction(() {
      _getSync(id);
      _raw.execute('DELETE FROM tags WHERE id = ?', [id]);
    });
  }

  @override
  Future<List<Tag>> tagsOf(String fileId) async {
    return (await tagsOfFiles([fileId]))[fileId] ?? const [];
  }

  @override
  Future<Map<String, List<Tag>>> tagsOfFiles(List<String> fileIds) async {
    final result = <String, List<Tag>>{};
    // Chunked to stay below SQLite's variable limit.
    for (var i = 0; i < fileIds.length; i += 500) {
      final chunk = fileIds.sublist(
        i,
        i + 500 > fileIds.length ? fileIds.length : i + 500,
      );
      final marks = List.filled(chunk.length, '?').join(',');
      final rows = _raw.select(
        'SELECT ft.file_id AS file_id, t.id AS id, t.name AS name '
        'FROM file_tags ft JOIN tags t ON t.id = ft.tag_id '
        'WHERE ft.file_id IN ($marks) ORDER BY t.name COLLATE NOCASE',
        chunk,
      );
      for (final r in rows) {
        result
            .putIfAbsent(r['file_id'] as String, () => [])
            .add(Tag(id: r['id'] as String, name: r['name'] as String));
      }
    }
    return result;
  }

  @override
  Future<void> assign(String fileId, String tagId) async {
    _db.transaction(() {
      if (_raw.select('SELECT 1 FROM files WHERE id = ?', [fileId]).isEmpty) {
        throw NotFoundException('File $fileId not found.');
      }
      _getSync(tagId);
      _raw.execute(
        'INSERT OR IGNORE INTO file_tags (file_id, tag_id) VALUES (?, ?)',
        [fileId, tagId],
      );
    });
  }

  @override
  Future<void> unassign(String fileId, String tagId) async {
    _raw.execute('DELETE FROM file_tags WHERE file_id = ? AND tag_id = ?', [
      fileId,
      tagId,
    ]);
  }
}
