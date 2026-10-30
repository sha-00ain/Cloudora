import 'dart:convert';

import 'entry_names.dart';

/// The recoverable placement stored in a Telegram message caption.
///
/// Phase 3 uploads will write this caption so the folder layout can be rebuilt
/// from Telegram alone after a reinstall. Format (one line):
/// `cloudora:v1 {"p":"/Docs/Work"}`.
const String captionPrefix = 'cloudora:v1 ';

String encodeCaption(List<String> folderSegments) {
  final body = <String, String>{'p': joinFolderPath(folderSegments)};
  return '$captionPrefix${jsonEncode(body)}';
}

/// Returns the folder path segments, or `null` when [caption] is not a
/// Cloudora caption or is malformed (the file is then simply unfiled).
List<String>? decodeCaption(String caption) {
  final text = caption.trim();
  if (!text.startsWith(captionPrefix)) return null;
  try {
    final decoded = jsonDecode(text.substring(captionPrefix.length));
    if (decoded is! Map) return null;
    final p = decoded['p'];
    if (p is! String) return null;
    return splitFolderPath(p);
  } on FormatException {
    return null;
  }
}
