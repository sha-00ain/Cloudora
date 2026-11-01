import 'dart:convert';
import 'dart:io';

import '../../domain/preview/file_preview_service.dart';

/// Reads at most [maxBytes] from the start of a file as lenient UTF-8.
class IoPreviewTextReader implements PreviewTextReader {
  const IoPreviewTextReader();

  @override
  Future<String> readText(String path, int maxBytes) async {
    final file = await File(path).open();
    try {
      final bytes = await file.read(maxBytes);
      return utf8.decode(bytes, allowMalformed: true);
    } finally {
      await file.close();
    }
  }
}
