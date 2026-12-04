import 'file_query.dart';
import 'index_exceptions.dart';
import 'index_models.dart';
import 'index_repositories.dart';

/// Result of a batch operation: what worked and what did not.
final class BatchResult {
  const BatchResult({this.done = const [], this.failed = const {}});
  final List<String> done;

  /// file id -> error
  final Map<String, Object> failed;
  bool get hasFailures => failed.isNotEmpty;
}

/// Trash semantics.
///
/// * Moving to the trash and restoring are local index changes only.
/// * [purgeFromTelegram] is the only code path that deletes Telegram messages.
///   It acts solely on records that are already in the trash, deletes in
///   chunks, and forgets a local row only after Telegram confirmed the delete.
/// * [forgetMissing] removes index rows for files already gone from Telegram.
/// * Files imported from other chats (see `ImportService`) are only ever
///   forgotten locally: when [storageChatId] is given, a message outside the
///   Cloudora storage channel is never deleted on Telegram.
class TrashService {
  TrashService({
    required FileRepository files,
    required RemoteMessageDeleter remote,
    this.chunkSize = 100,
    Future<int?> Function()? storageChatId,
  }) : _files = files,
       _remote = remote,
       _storageChatId = storageChatId;

  final FileRepository _files;
  final RemoteMessageDeleter _remote;
  final int chunkSize;
  final Future<int?> Function()? _storageChatId;

  Future<BatchResult> trash(List<String> ids) =>
      _each(ids, (id) => _files.trash(id));

  Future<BatchResult> restore(List<String> ids) =>
      _each(ids, (id) => _files.restore(id));

  Future<BatchResult> _each(
    List<String> ids,
    Future<Object?> Function(String) op,
  ) async {
    final done = <String>[];
    final failed = <String, Object>{};
    for (final id in ids) {
      try {
        await op(id);
        done.add(id);
      } on IndexException catch (e) {
        failed[id] = e;
      }
    }
    return BatchResult(done: done, failed: failed);
  }

  /// Permanently deletes the Telegram messages of trashed files.
  Future<BatchResult> purgeFromTelegram(List<String> ids) async {
    final done = <String>[];
    final failed = <String, Object>{};
    final byChat = <int, List<FileRecord>>{};
    for (final id in ids) {
      final f = await _files.get(id);
      if (f == null) {
        failed[id] = NotFoundException('File $id not found.');
      } else if (f.trashedAt == null) {
        // Safety: live files are never deleted from Telegram.
        failed[id] = const InvalidMoveException('File is not in the trash.');
      } else {
        byChat.putIfAbsent(f.remote.chatId, () => []).add(f);
      }
    }
    final guard = _storageChatId;
    final storage = guard == null ? null : await guard();
    for (final entry in byChat.entries) {
      final list = entry.value;
      if (guard != null && entry.key != storage) {
        // Not our storage channel: remove the local rows only.
        for (final f in list) {
          await _files.forget(f.id);
          done.add(f.id);
        }
        continue;
      }
      for (var i = 0; i < list.length; i += chunkSize) {
        final chunk = list.sublist(
          i,
          i + chunkSize > list.length ? list.length : i + chunkSize,
        );
        try {
          await _remote.deleteMessages(entry.key, [
            for (final f in chunk) f.remote.messageId,
          ]);
        } catch (e) {
          for (final f in chunk) {
            failed[f.id] = e;
          }
          continue;
        }
        for (final f in chunk) {
          await _files.forget(f.id);
          done.add(f.id);
        }
      }
    }
    return BatchResult(done: done, failed: failed);
  }

  /// Empties the trash on Telegram.
  Future<BatchResult> emptyTrash() async {
    final all = await _files.query(
      const FileQuery(anyFolder: true, trash: TrashScope.only, limit: 100000),
    );
    return purgeFromTelegram([for (final f in all) f.id]);
  }

  /// Removes index rows of files that are already missing on Telegram.
  Future<BatchResult> forgetMissing(List<String> ids) async {
    final done = <String>[];
    final failed = <String, Object>{};
    for (final id in ids) {
      final f = await _files.get(id);
      if (f == null || f.state != FileState.missing) {
        failed[id] = const InvalidMoveException('File is not missing.');
        continue;
      }
      await _files.forget(id);
      done.add(id);
    }
    return BatchResult(done: done, failed: failed);
  }
}
