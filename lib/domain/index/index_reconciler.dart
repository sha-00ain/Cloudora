import 'caption_codec.dart';
import 'entry_names.dart';
import 'index_models.dart';
import 'index_repositories.dart';

/// Counts of what one reconciliation changed.
final class ReconcileReport {
  const ReconcileReport({
    this.added = 0,
    this.updated = 0,
    this.restored = 0,
    this.markedMissing = 0,
    this.skippedMissingCheck = false,
    this.ignoredOtherChat = 0,
  });

  final int added;

  /// Existing records whose size/MIME/unique id changed on Telegram.
  final int updated;

  /// Records that were `missing` and are back on Telegram.
  final int restored;
  final int markedMissing;

  /// True when the listing was incomplete, so nothing was marked missing.
  final bool skippedMissingCheck;
  final int ignoredOtherChat;

  @override
  String toString() =>
      'ReconcileReport(added: $added, updated: $updated, restored: $restored, '
      'markedMissing: $markedMissing, skipped: $skippedMissingCheck)';
}

/// Brings the local index in line with what Telegram currently holds.
///
/// Rules:
///  * New remote file -> new record, placed by its caption path (or the root),
///    renamed `name (2)` if the name is taken.
///  * Known remote file -> only remote metadata is refreshed. The user's local
///    placement and name always win.
///  * Local record whose message is absent from a COMPLETE listing -> state
///    `missing`. The record is kept (tags/placement survive and the file may
///    come back), never deleted automatically.
///  * Incomplete listing -> nothing is marked missing.
///  * This class only reads from [RemoteIndexSource] data and writes local
///    rows. It has no way to delete or edit Telegram messages.
class IndexReconciler {
  IndexReconciler({
    required FolderRepository folders,
    required FileRepository files,
  }) : _folders = folders,
       _files = files;

  final FolderRepository _folders;
  final FileRepository _files;

  /// [defaultPath] is the folder path for new files whose caption carries no
  /// path. With [useCaptionPath] false the caption is ignored (imported chats
  /// have captions that mean something else).
  Future<ReconcileReport> reconcile(
    RemoteListing listing, {
    List<String>? defaultPath,
    bool useCaptionPath = true,
  }) async {
    var added = 0;
    var updated = 0;
    var restored = 0;
    var ignored = 0;
    final seen = <RemoteKey>{};

    for (final remote in listing.files) {
      if (remote.key.chatId != listing.chatId) {
        ignored++;
        continue;
      }
      if (!seen.add(remote.key)) continue; // duplicate in the listing

      final existing = await _files.byRemote(remote.key);
      if (existing == null) {
        await _insertNew(remote, defaultPath, useCaptionPath);
        added++;
        continue;
      }

      var current = existing;
      if (current.state == FileState.missing) {
        current = await _files.setState(current.id, FileState.present);
        restored++;
      }
      if (current.size != remote.size ||
          current.mimeType != remote.mimeType ||
          current.remoteUniqueId != remote.uniqueId) {
        await _files.updateRemoteMetadata(
          current.id,
          size: remote.size,
          mimeType: remote.mimeType,
          remoteUniqueId: remote.uniqueId,
        );
        updated++;
      }
    }

    var missing = 0;
    if (listing.complete) {
      for (final record in await _files.all()) {
        if (record.remote.chatId != listing.chatId) continue;
        if (record.state == FileState.present &&
            !seen.contains(record.remote)) {
          await _files.setState(record.id, FileState.missing);
          missing++;
        }
      }
    }

    return ReconcileReport(
      added: added,
      updated: updated,
      restored: restored,
      markedMissing: missing,
      skippedMissingCheck: !listing.complete,
      ignoredOtherChat: ignored,
    );
  }

  Future<void> _insertNew(
    RemoteFile remote,
    List<String>? defaultPath,
    bool useCaptionPath,
  ) async {
    final segments =
        (useCaptionPath ? decodeCaption(remote.caption) : null) ?? defaultPath;
    final folderId = segments == null
        ? null
        : await _folders.ensurePath(segments);

    var base = remote.fileName.trim();
    try {
      base = validateEntryName(base);
    } on Exception {
      base = 'file-${remote.key.messageId}';
    }
    final siblings = (await _files.list(
      folderId,
    )).map((f) => f.name.toLowerCase()).toSet();
    final name = uniqueName(base, (c) => siblings.contains(c.toLowerCase()));

    await _files.insert(
      NewFile(
        folderId: folderId,
        name: name,
        size: remote.size,
        mimeType: remote.mimeType,
        remote: remote.key,
        remoteUniqueId: remote.uniqueId,
      ),
    );
  }
}
