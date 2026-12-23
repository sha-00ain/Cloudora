import '../index/index_models.dart';
import '../index/index_repositories.dart';
import 'share_models.dart';
import 'share_ports.dart';

/// Sends files (and whole folders) from the user's drive to other Telegram
/// chats. The files are copied: the drive itself is never changed.
class ShareService {
  ShareService({
    required FileRepository files,
    required FolderRepository folders,
    required ShareGateway gateway,
    this.batchSize = 100, // Telegram forwards at most 100 messages per call
  }) : _files = files,
       _folders = folders,
       _gateway = gateway;

  final FileRepository _files;
  final FolderRepository _folders;
  final ShareGateway _gateway;
  final int batchSize;

  Future<List<ShareTarget>> targets() => _gateway.targets();

  /// Every file that would be sent for this selection: the chosen files plus
  /// everything inside the chosen folders (all levels). Trashed files and
  /// files that are missing on Telegram are skipped; duplicates are removed.
  Future<List<FileRecord>> collect({
    List<String> fileIds = const [],
    List<String> folderIds = const [],
  }) async {
    final byId = <String, FileRecord>{};
    for (final id in fileIds) {
      final f = await _files.get(id);
      if (f != null) byId[f.id] = f;
    }
    if (folderIds.isNotEmpty) {
      final all = await _folders.all();
      final children = <String?, List<String>>{};
      for (final f in all) {
        children.putIfAbsent(f.parentId, () => []).add(f.id);
      }
      final seen = <String>{};
      final queue = [...folderIds];
      while (queue.isNotEmpty) {
        final id = queue.removeLast();
        if (!seen.add(id)) continue;
        queue.addAll(children[id] ?? const []);
        for (final f in await _files.list(id)) {
          byId[f.id] = f;
        }
      }
    }
    return [
      for (final f in byId.values)
        if (f.trashedAt == null && f.state == FileState.present) f,
    ]..sort((a, b) => a.remote.messageId.compareTo(b.remote.messageId));
  }

  Future<ShareOutcome> share({
    List<String> fileIds = const [],
    List<String> folderIds = const [],
    required List<ShareTarget> targets,
  }) async {
    final files = await collect(fileIds: fileIds, folderIds: folderIds);
    if (files.isEmpty || targets.isEmpty) {
      return ShareOutcome(
        files: files.length,
        deliveredTo: const [],
        failedTo: const [],
      );
    }
    final byChat = <int, List<int>>{};
    for (final f in files) {
      byChat.putIfAbsent(f.remote.chatId, () => []).add(f.remote.messageId);
    }
    final delivered = <ShareTarget>[];
    final failed = <ShareTarget>[];
    for (final target in targets) {
      var ok = true;
      for (final entry in byChat.entries) {
        final ids = entry.value;
        for (var i = 0; i < ids.length; i += batchSize) {
          final end = i + batchSize > ids.length ? ids.length : i + batchSize;
          try {
            await _gateway.forward(
              fromChatId: entry.key,
              messageIds: ids.sublist(i, end),
              toChatId: target.chatId,
            );
          } on Object {
            ok = false;
            break;
          }
        }
        if (!ok) break;
      }
      (ok ? delivered : failed).add(target);
    }
    return ShareOutcome(
      files: files.length,
      deliveredTo: delivered,
      failedTo: failed,
    );
  }
}
