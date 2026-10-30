import 'index_models.dart';

/// Virtual folder tree. Purely local: no method here can reach Telegram.
abstract interface class FolderRepository {
  Future<Folder?> get(String id);

  /// Direct children of [parentId] (`null` = root), sorted by name.
  Future<List<Folder>> children(String? parentId);

  /// Every folder, parents before children.
  Future<List<Folder>> all();

  /// Path segments from the root down to [id], or `null` if it does not exist.
  Future<List<String>?> pathOf(String id);

  Future<Folder> create({String? parentId, required String name});

  Future<Folder> rename(String id, String newName);

  /// Moves [id] under [newParentId] (`null` = root). Throws
  /// `InvalidMoveException` for a move into itself or a descendant.
  Future<Folder> move(String id, {String? newParentId});

  /// Removes the folder. Never deletes Telegram messages.
  Future<void> remove(String id, {required FolderRemoval mode});

  /// Returns the id of the folder at [segments], creating missing folders.
  /// An empty list is the root and returns `null`.
  Future<String?> ensurePath(List<String> segments);
}

/// File records. [forget] drops only the local row.
abstract interface class FileRepository {
  Future<FileRecord?> get(String id);
  Future<FileRecord?> byRemote(RemoteKey key);

  /// Files directly inside [folderId] (`null` = root), sorted by name.
  Future<List<FileRecord>> list(String? folderId, {bool trashed = false});

  /// Every record including trashed and missing ones.
  Future<List<FileRecord>> all();

  /// Inserts a record. A name clash in the folder is resolved by the caller;
  /// this throws `NameConflictException`.
  Future<FileRecord> insert(NewFile file);

  Future<FileRecord> rename(String id, String newName);
  Future<FileRecord> move(String id, {String? folderId});

  Future<FileRecord> setState(String id, FileState state);

  /// Refreshes size/MIME/unique id from Telegram without touching placement.
  Future<FileRecord> updateRemoteMetadata(
    String id, {
    required int size,
    required String mimeType,
    required String remoteUniqueId,
  });

  Future<FileRecord> trash(String id);

  /// Back to the folder it came from if that still exists, otherwise the root.
  Future<FileRecord> restore(String id);

  /// Deletes the local row only. The Telegram message is untouched, so the
  /// next reconciliation will list it again.
  Future<void> forget(String id);
}

/// Read-only view of the Telegram storage chat. There is intentionally no
/// delete/edit method: the index layer cannot remove remote messages.
abstract interface class RemoteIndexSource {
  Future<RemoteListing> listAll({void Function(int found)? onProgress});
}

/// Small key/value area in the index database.
abstract interface class IndexMetaStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}
