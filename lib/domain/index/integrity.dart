import 'dart:convert';

import 'index_models.dart';
import 'index_repositories.dart';

/// What a health check of the local index found.
final class IntegrityReport {
  const IntegrityReport({
    required this.checked,
    required this.missing,
    required this.zeroSize,
  });

  /// Files looked at (trashed files are not).
  final int checked;

  /// Gone from Telegram (deleted there, or the chat is no longer readable).
  final List<FileRecord> missing;

  /// Telegram reports a size of 0 for a file that is still present. Often a
  /// failed or interrupted upload.
  final List<FileRecord> zeroSize;

  int get problems => missing.length + zeroSize.length;
  bool get healthy => problems == 0;

  /// Pure: looks only at the records it is given.
  static IntegrityReport of(Iterable<FileRecord> files) {
    final missing = <FileRecord>[];
    final zero = <FileRecord>[];
    var checked = 0;
    for (final f in files) {
      if (f.isTrashed) continue;
      checked++;
      if (f.state == FileState.missing) {
        missing.add(f);
      } else if (f.size <= 0) {
        zero.add(f);
      }
    }
    return IntegrityReport(checked: checked, missing: missing, zeroSize: zero);
  }
}

/// Short private notes attached to files. They live only in the local index
/// (never on Telegram) and are not part of an index rebuild.
class FileNotes {
  FileNotes(this._meta);

  final IndexMetaStore _meta;

  static const _prefix = 'note:';
  static const maxLength = 2000;

  Future<String> read(String fileId) async =>
      await _meta.read('$_prefix$fileId') ?? '';

  /// Saves [text] (trimmed, cut to [maxLength]); an empty text removes the
  /// note. Returns what was stored.
  Future<String> write(String fileId, String text) async {
    var t = text.trim();
    if (t.length > maxLength) t = t.substring(0, maxLength);
    await _meta.write('$_prefix$fileId', t);
    return t;
  }

  /// Which of [fileIds] have a note.
  Future<Set<String>> withNotes(Iterable<String> fileIds) async {
    final out = <String>{};
    for (final id in fileIds) {
      if ((await _meta.read('$_prefix$id'))?.isNotEmpty ?? false) out.add(id);
    }
    return out;
  }
}

/// First non-empty line of a note, at most 80 characters.
String noteSummary(String text) {
  final first = const LineSplitter()
      .convert(text)
      .firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
  return first.length > 80 ? '${first.substring(0, 80)}…' : first;
}
