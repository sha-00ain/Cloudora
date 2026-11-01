import 'index_exceptions.dart';

const int maxTagLength = 40;

/// A user label attached to files. Local only.
final class Tag {
  const Tag({required this.id, required this.name, this.fileCount = 0});

  final String id;
  final String name;

  /// Number of live (non-trashed) files carrying the tag.
  final int fileCount;

  @override
  bool operator ==(Object other) =>
      other is Tag && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);

  @override
  String toString() => 'Tag($name)';
}

/// Trims and validates a tag name. Tags may contain `/` (unlike paths) but not
/// control characters, and are at most [maxTagLength] long.
String validateTagName(String raw) {
  final name = raw.trim();
  if (name.isEmpty) throw const InvalidNameException('Tag is empty.');
  if (name.length > maxTagLength) {
    throw const InvalidNameException('Tag is too long.');
  }
  for (final unit in name.codeUnits) {
    if (unit < 0x20 || unit == 0x7f) {
      throw const InvalidNameException('Tag contains a control character.');
    }
  }
  return name;
}
