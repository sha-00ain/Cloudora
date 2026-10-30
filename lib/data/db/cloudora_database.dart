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
  ];

  static int get currentVersion => migrations.length;

  /// Opens (creating if needed) the database file at [path].
  static CloudoraDatabase open(String path) =>
      _initialize(sqlite3.open(path), file: true);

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
