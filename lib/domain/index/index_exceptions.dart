/// Errors raised by the file index. Messages are for logs/tests; the UI maps
/// the type to localized text.
sealed class IndexException implements Exception {
  const IndexException(this.message);
  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// The name is empty, too long, or contains a character that cannot be part
/// of a virtual path.
final class InvalidNameException extends IndexException {
  const InvalidNameException(super.message);
}

/// A sibling with the same name (case-insensitive) already exists.
final class NameConflictException extends IndexException {
  const NameConflictException(super.message);
}

final class NotFoundException extends IndexException {
  const NotFoundException(super.message);
}

/// For example moving a folder into itself or one of its descendants.
final class InvalidMoveException extends IndexException {
  const InvalidMoveException(super.message);
}

/// The stored data cannot be read (unknown snapshot version, bad JSON, a
/// database from a newer app version).
final class IndexFormatException extends IndexException {
  const IndexFormatException(super.message);
}

/// The Telegram storage chat recorded in the index no longer exists. Nothing
/// is created automatically: the user must confirm creating a new one.
final class StorageChatMissingException extends IndexException {
  const StorageChatMissingException(super.message);
}
