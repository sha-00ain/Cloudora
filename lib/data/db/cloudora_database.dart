import 'dart:io';
import 'dart:math';

import 'package:sqlite3/sqlite3.dart';

import '../../domain/index/index_exceptions.dart';
import '../../domain/index/index_repositories.dart';

/// Source of unique ids for folders and files.
typedef IdGenerator = String Function();

/// Source of "now"; replaced in tests.
typedef Clock = DateTime Function();

final Random _secureRandom = Random.secure();

/// 128-bit random id as 32 hex characters.
String generateId() {
  final bytes = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// The local index database (SQLite).
///
/// Schema versioning uses SQLite's `PRAGMA user_version`. Each entry of
/// [migrations] upgrades the schema by one version and runs in its own
/// transaction; a failure rolls that step back and leaves the database at the
/// previous version. A database written by a newer app is refused rather than
/// modified.
class CloudoraDatabase implements IndexMetaStore {
  CloudoraDatabase._(this.raw);

  /// The underlying connection. Only the repositories in this folder use it.
  final Database raw;

  /// Schema steps. Index `i` upgrades version `i` to `i + 1`.
  static const List<List<String>> migrations = [
    // v1: virtual folders, file records, key/value metadata.
    [
      '''
CREATE TABLE folders (
  id TEXT PRIMARY KEY,
  parent_id TEXT REFERENCES folders(id),
  name TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
)''',
      'CREATE UNIQUE INDEX folders_sibling_name '
          'ON folders(IFNULL(parent_id, \'\'), name COLLATE NOCASE)',
      '''
CREATE TABLE files (
  id TEXT PRIMARY KEY,
  folder_id TEXT REFERENCES folders(id),
  name TEXT NOT NULL,
  size INTEGER NOT NULL,
  mime_type TEXT NOT NULL,
  remote_chat_id INTEGER NOT NULL,
  remote_message_id INTEGER NOT NULL,
  remote_unique_id TEXT NOT NULL,
  state TEXT NOT NULL CHECK (state IN ('present', 'missing')),
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  trashed_at INTEGER,
  trashed_from_folder_id TEXT,
  UNIQUE (remote_chat_id, remote_message_id)
)''',
      'CREATE UNIQUE INDEX files_sibling_name '
          'ON files(IFNULL(folder_id, \'\'), name COLLATE NOCASE) '
          'WHERE trashed_at IS NULL',
      'CREATE INDEX files_by_folder ON files(folder_id)',
      'CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
    ],
    // v2: persisted transfers (uploads/downloads).
    [
      '''
CREATE TABLE transfers (
  id TEXT PRIMARY KEY,
  kind TEXT NOT NULL CHECK (kind IN ('upload', 'download')),
  state TEXT NOT NULL CHECK (state IN
    ('queued', 'running', 'succeeded', 'failed', 'cancelled', 'interrupted')),
  local_path TEXT NOT NULL,
  display_name TEXT NOT NULL,
  folder_id TEXT,
  file_id TEXT,
  total_bytes INTEGER NOT NULL,
  done_bytes INTEGER NOT NULL DEFAULT 0,
  attempt INTEGER NOT NULL DEFAULT 1,
  failure_kind TEXT,
  failure_message TEXT NOT NULL DEFAULT '',
  dedupe_key TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
)''',
      'CREATE UNIQUE INDEX transfers_active_key ON transfers(dedupe_key) '
          "WHERE state IN ('queued', 'running')",
      'CREATE INDEX transfers_by_state ON transfers(state)',
    ],
    // v3: starred files, "recently opened", tags.
    [
      'ALTER TABLE files ADD COLUMN starred INTEGER NOT NULL DEFAULT 0',
      'ALTER TABLE files ADD COLUMN last_opened_at INTEGER',
      '''
CREATE TABLE tags (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  created_at INTEGER NOT NULL
)''',
      'CREATE UNIQUE INDEX tags_name ON tags(name COLLATE NOCASE)',
      '''
CREATE TABLE file_tags (
  file_id TEXT NOT NULL REFERENCES files(id) ON DELETE CASCADE,
  tag_id TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
  PRIMARY KEY (file_id, tag_id)
)''',
      'CREATE INDEX file_tags_by_tag ON file_tags(tag_id)',
    ],
  ];

  static int get currentVersion => migrations.length;

  /// Opens (creating if needed) the database file at [path].
  static CloudoraDatabase open(String path) =>
      _initialize(sqlite3.open(path), file: true);

  /// Opens the database at [path]; if the file is damaged (not a database, or
  /// failing `PRAGMA quick_check`) it is moved aside as `<path>.corrupt-<ms>`
  /// (with its -wal/-shm files; only the three newest copies are kept) and a
  /// fresh database is created. The index is rebuilt from Telegram on the next
  /// refresh; stars and tags are local-only and are lost.
  ///
  /// A database from a *newer* app version is never moved aside: that error is
  /// rethrown untouched.
  static ({CloudoraDatabase db, bool recovered}) openRecovering(String path) {
    try {
      final db = open(path);
      final rows = db.raw.select('PRAGMA quick_check');
      if (rows.length == 1 && rows.first.values.first == 'ok') {
        return (db: db, recovered: false);
      }
      db.close();
    } on IndexFormatException {
      rethrow;
    } on SqliteException {
      // Fall through to quarantine.
    }
    _quarantine(path);
    return (db: open(path), recovered: true);
  }

  static void _quarantine(String path) {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    for (final suffix in const ['', '-wal', '-shm']) {
      final f = File('$path$suffix');
      if (f.existsSync()) {
        try {
          f.renameSync('$path.corrupt-$stamp$suffix');
        } on FileSystemException {
          try {
            f.deleteSync();
          } on FileSystemException {
            // A locked file will make the following open fail visibly.
          }
        }
      }
    }
    try {
      final dir = File(path).parent;
      final old =
          dir
              .listSync()
              .whereType<File>()
              .where((f) => RegExp(r'\.corrupt-\d+$').hasMatch(f.path))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));
      for (final f in old.take(old.length > 3 ? old.length - 3 : 0)) {
        f.deleteSync();
      }
    } on FileSystemException {
      // Housekeeping only.
    }
  }

  /// Deletes every user-visible row (files, folders, tags, transfers) and the
  /// meta values (storage channel, account binding). Used when the index
  /// belonged to a different Telegram account.
  void clearAll() {
    transaction(() {
      for (final t in const [
        'file_tags',
        'tags',
        'transfers',
        'files',
        'folders',
        'meta',
      ]) {
        raw.execute('DELETE FROM $t');
      }
    });
  }

  static CloudoraDatabase inMemory() =>
      _initialize(sqlite3.openInMemory(), file: false);

  static CloudoraDatabase _initialize(Database db, {required bool file}) {
    try {
      db.execute('PRAGMA foreign_keys = ON');
      db.execute('PRAGMA busy_timeout = 5000');
      if (file) db.execute('PRAGMA journal_mode = WAL');
      final result = CloudoraDatabase._(db).._migrate();
      return result;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  int get schemaVersion {
    final rows = raw.select('PRAGMA user_version');
    return rows.first['user_version'] as int;
  }

  void _migrate() {
    final from = schemaVersion;
    if (from > currentVersion) {
      throw IndexFormatException(
        'Database schema $from is newer than this app supports '
        '($currentVersion). Update Cloudora.',
      );
    }
    for (var v = from; v < currentVersion; v++) {
      transaction(() {
        for (final statement in migrations[v]) {
          raw.execute(statement);
        }
        raw.execute('PRAGMA user_version = ${v + 1}');
      });
    }
  }

  /// Runs [body] in one transaction. Bodies must be synchronous and must not
  /// nest another [transaction].
  T transaction<T>(T Function() body) {
    raw.execute('BEGIN IMMEDIATE');
    try {
      final result = body();
      raw.execute('COMMIT');
      return result;
    } catch (_) {
      raw.execute('ROLLBACK');
      rethrow;
    }
  }

  void close() => raw.close();

  // ----------------------------------------------------------- IndexMetaStore

  @override
  Future<String?> read(String key) async {
    final rows = raw.select('SELECT value FROM meta WHERE key = ?', [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  @override
  Future<void> write(String key, String value) async {
    raw.execute(
      'INSERT INTO meta(key, value) VALUES(?, ?) '
      'ON CONFLICT(key) DO UPDATE SET value = excluded.value',
      [key, value],
    );
  }
}
