import 'package:sqlite3/sqlite3.dart';

import '../../domain/index/index_exceptions.dart';
import '../../domain/transfers/transfer_models.dart';
import '../../domain/transfers/transfer_repository.dart';
import 'cloudora_database.dart';

class SqliteTransferRepository implements TransferRepository {
  SqliteTransferRepository(this._db, {IdGenerator? ids, Clock? clock})
    : _ids = ids ?? generateId,
      _clock = clock ?? DateTime.now;

  final CloudoraDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;

  Database get _raw => _db.raw;

  static const _columns =
      'id, kind, state, local_path, display_name, folder_id, file_id, '
      'total_bytes, done_bytes, attempt, failure_kind, failure_message, '
      'created_at, updated_at';

  int _now() => _clock().toUtc().millisecondsSinceEpoch;

  static DateTime _time(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

  Transfer _map(Row r) => Transfer(
    id: r['id'] as String,
    kind: r['kind'] == 'upload' ? TransferKind.upload : TransferKind.download,
    state: TransferState.values.byName(r['state'] as String),
    localPath: r['local_path'] as String,
    displayName: r['display_name'] as String,
    folderId: r['folder_id'] as String?,
    fileId: r['file_id'] as String?,
    totalBytes: r['total_bytes'] as int,
    doneBytes: r['done_bytes'] as int,
    attempt: r['attempt'] as int,
    failureKind: r['failure_kind'] == null
        ? null
        : TransferFailureKind.values.byName(r['failure_kind'] as String),
    failureMessage: r['failure_message'] as String,
    createdAt: _time(r['created_at'] as int),
    updatedAt: _time(r['updated_at'] as int),
  );

  Transfer _getSync(String id) {
    final rows = _raw.select('SELECT $_columns FROM transfers WHERE id = ?', [
      id,
    ]);
    if (rows.isEmpty) throw NotFoundException('Transfer $id does not exist.');
    return _map(rows.first);
  }

  String? _activeWithKey(String key, {String? exceptId}) {
    final rows = _raw.select(
      'SELECT id FROM transfers '
      "WHERE dedupe_key = ? AND state IN ('queued', 'running') AND id <> ?",
      [key, exceptId ?? ''],
    );
    return rows.isEmpty ? null : rows.first['id'] as String;
  }

  @override
  Future<Transfer> create(NewTransfer t) async {
    return _db.transaction(() {
      final existing = _activeWithKey(t.dedupeKey);
      if (existing != null) throw DuplicateTransferException(existing);
      final id = _ids();
      final now = _now();
      _raw.execute(
        'INSERT INTO transfers(id, kind, state, local_path, display_name, '
        'folder_id, file_id, total_bytes, done_bytes, attempt, '
        'failure_message, dedupe_key, created_at, updated_at) '
        "VALUES(?, ?, 'queued', ?, ?, ?, ?, ?, 0, 1, '', ?, ?, ?)",
        [
          id,
          t.kind.name,
          t.localPath,
          t.displayName,
          t.folderId,
          t.fileId,
          t.totalBytes,
          t.dedupeKey,
          now,
          now,
        ],
      );
      return _getSync(id);
    });
  }

  @override
  Future<Transfer?> get(String id) async {
    final rows = _raw.select('SELECT $_columns FROM transfers WHERE id = ?', [
      id,
    ]);
    return rows.isEmpty ? null : _map(rows.first);
  }

  @override
  Future<List<Transfer>> all() async {
    final rows = _raw.select(
      'SELECT $_columns FROM transfers ORDER BY created_at DESC, id DESC',
    );
    return rows.map(_map).toList(growable: false);
  }

  @override
  Future<List<Transfer>> queued() async {
    final rows = _raw.select(
      'SELECT $_columns FROM transfers WHERE state = \'queued\' '
      'ORDER BY created_at ASC, id ASC',
    );
    return rows.map(_map).toList(growable: false);
  }

  @override
  Future<Transfer> setState(
    String id,
    TransferState state, {
    TransferFailureKind? failureKind,
    String failureMessage = '',
  }) async {
    return _db.transaction(() {
      _getSync(id);
      _raw.execute(
        'UPDATE transfers SET state = ?, failure_kind = ?, '
        'failure_message = ?, updated_at = ? WHERE id = ?',
        [state.name, failureKind?.name, failureMessage, _now(), id],
      );
      return _getSync(id);
    });
  }

  @override
  Future<Transfer> setProgress(
    String id,
    int doneBytes, {
    int? totalBytes,
  }) async {
    return _db.transaction(() {
      _getSync(id);
      _raw.execute(
        'UPDATE transfers SET done_bytes = ?, '
        'total_bytes = COALESCE(?, total_bytes), updated_at = ? WHERE id = ?',
        [doneBytes, totalBytes, _now(), id],
      );
      return _getSync(id);
    });
  }

  @override
  Future<Transfer> setFile(String id, String fileId) async {
    return _db.transaction(() {
      _getSync(id);
      _raw.execute(
        'UPDATE transfers SET file_id = ?, updated_at = ? WHERE id = ?',
        [fileId, _now(), id],
      );
      return _getSync(id);
    });
  }

  @override
  Future<Transfer> setLocalPath(String id, String path) async {
    return _db.transaction(() {
      _getSync(id);
      _raw.execute(
        'UPDATE transfers SET local_path = ?, updated_at = ? WHERE id = ?',
        [path, _now(), id],
      );
      return _getSync(id);
    });
  }

  @override
  Future<Transfer> requeue(String id) async {
    return _db.transaction(() {
      _getSync(id);
      final key =
          _raw.select('SELECT dedupe_key FROM transfers WHERE id = ?', [
                id,
              ]).first['dedupe_key']
              as String;
      final clash = _activeWithKey(key, exceptId: id);
      if (clash != null) throw DuplicateTransferException(clash);
      _raw.execute(
        "UPDATE transfers SET state = 'queued', attempt = attempt + 1, "
        "done_bytes = 0, failure_kind = NULL, failure_message = '', "
        'updated_at = ? WHERE id = ?',
        [_now(), id],
      );
      return _getSync(id);
    });
  }

  @override
  Future<int> interruptActive() async {
    return _db.transaction(() {
      _raw.execute(
        "UPDATE transfers SET state = 'interrupted', updated_at = ? "
        "WHERE state IN ('queued', 'running')",
        [_now()],
      );
      return _raw.updatedRows;
    });
  }

  @override
  Future<int> clearFinished() async {
    return _db.transaction(() {
      _raw.execute(
        "DELETE FROM transfers WHERE state NOT IN ('queued', 'running')",
      );
      return _raw.updatedRows;
    });
  }
}
