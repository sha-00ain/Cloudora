/// Whether the Telegram message behind a file record was seen in the last
/// complete remote listing.
enum FileState { present, missing }

/// A virtual folder. Folders exist only in Cloudora's local index; they are
/// not Telegram objects and removing one never touches Telegram.
final class Folder {
  const Folder({
    required this.id,
    required this.parentId,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;

  /// `null` means the (implicit) root.
  final String? parentId;
  final String name;
  final DateTime createdAt;
  final DateTime updatedAt;

  @override
  bool operator ==(Object other) =>
      other is Folder &&
      other.id == id &&
      other.parentId == parentId &&
      other.name == name;

  @override
  int get hashCode => Object.hash(id, parentId, name);

  @override
  String toString() => 'Folder($id, $name)';
}

/// Identity of a Telegram message. A file record is bound to exactly one.
final class RemoteKey {
  const RemoteKey(this.chatId, this.messageId);

  final int chatId;
  final int messageId;

  @override
  bool operator ==(Object other) =>
      other is RemoteKey &&
      other.chatId == chatId &&
      other.messageId == messageId;

  @override
  int get hashCode => Object.hash(chatId, messageId);

  @override
  String toString() => 'RemoteKey($chatId:$messageId)';
}

/// A file as known to the local index.
final class FileRecord {
  const FileRecord({
    required this.id,
    required this.folderId,
    required this.name,
    required this.size,
    required this.mimeType,
    required this.remote,
    required this.remoteUniqueId,
    required this.state,
    required this.createdAt,
    required this.updatedAt,
    required this.trashedAt,
    this.starred = false,
    this.lastOpenedAt,
  });

  final String id;

  /// `null` means the root.
  final String? folderId;
  final String name;
  final int size;
  final String mimeType;
  final RemoteKey remote;
  final String remoteUniqueId;
  final FileState state;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Set while the record is in the local trash. Trashing is local only.
  final DateTime? trashedAt;

  final bool starred;

  /// Last time the user downloaded or previewed the file (for Recent).
  final DateTime? lastOpenedAt;

  bool get isTrashed => trashedAt != null;

  @override
  bool operator ==(Object other) =>
      other is FileRecord &&
      other.id == id &&
      other.folderId == folderId &&
      other.name == name &&
      other.state == state &&
      other.starred == starred &&
      other.trashedAt == trashedAt;

  @override
  int get hashCode =>
      Object.hash(id, folderId, name, state, trashedAt, starred);

  @override
  String toString() => 'FileRecord($id, $name, $state)';
}

/// Data needed to create a [FileRecord].
final class NewFile {
  const NewFile({
    required this.folderId,
    required this.name,
    required this.size,
    required this.mimeType,
    required this.remote,
    required this.remoteUniqueId,
  });

  final String? folderId;
  final String name;
  final int size;
  final String mimeType;
  final RemoteKey remote;
  final String remoteUniqueId;
}

/// A document message found in the Telegram storage chat.
final class RemoteFile {
  const RemoteFile({
    required this.key,
    required this.uniqueId,
    required this.fileName,
    required this.size,
    required this.mimeType,
    required this.caption,
    required this.date,
  });

  final RemoteKey key;
  final String uniqueId;
  final String fileName;
  final int size;
  final String mimeType;
  final String caption;
  final DateTime date;
}

/// Result of listing the storage chat. [complete] is true only when the whole
/// history was read without error; a partial listing must never be used to
/// conclude that a file is gone.
final class RemoteListing {
  const RemoteListing({
    required this.chatId,
    required this.files,
    required this.complete,
  });

  final int chatId;
  final List<RemoteFile> files;
  final bool complete;
}

/// What happens to the contents of a removed folder.
enum FolderRemoval {
  /// Sub-folders and files move to the removed folder's parent.
  moveContentsUp,

  /// Files in the whole subtree go to the local trash; folders are removed.
  trashContents,
}

/// A chat the user may choose to adopt as the Cloudora storage channel.
final class StorageChatCandidate {
  const StorageChatCandidate(this.chatId, this.title);

  final int chatId;
  final String title;
}
