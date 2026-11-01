import '../index/index_models.dart';
import '../index/index_repositories.dart';
import '../index/file_categories.dart';
import '../transfers/transfer_ports.dart';

const int maxImagePreviewBytes = 25 * 1024 * 1024;
const int maxTextPreviewBytes = 256 * 1024;

const _textExtensions = {
  'txt',
  'md',
  'json',
  'csv',
  'log',
  'xml',
  'yaml',
  'yml',
  'ini',
  'html',
};

enum PreviewKind { image, text, unsupported, tooLarge }

/// Reads the beginning of a local text file. Implemented with dart:io in data/.
abstract interface class PreviewTextReader {
  Future<String> readText(String path, int maxBytes);
}

/// A prepared preview. Call [release] when the viewer closes.
final class FilePreview {
  FilePreview._(this.kind, this.file, {this.path, this.text, this.release_});
  final PreviewKind kind;
  final FileRecord file;
  final String? path;
  final String? text;
  final Future<void> Function()? release_;

  Future<void> release() async => release_?.call();
}

/// Downloads a file into Telegram's cache just for viewing. Nothing is saved
/// to the user's folders; the cache copy is dropped on [FilePreview.release].
class FilePreviewService {
  FilePreviewService({
    required TransferBackend backend,
    required FileRepository files,
    required PreviewTextReader reader,
  }) : _backend = backend,
       _files = files,
       _reader = reader;

  final TransferBackend _backend;
  final FileRepository _files;
  final PreviewTextReader _reader;

  static PreviewKind classify(FileRecord f) {
    final cat = categoryOf(f.name, f.mimeType);
    if (cat == FileCategory.image) {
      return f.size > maxImagePreviewBytes
          ? PreviewKind.tooLarge
          : PreviewKind.image;
    }
    final isText =
        f.mimeType.toLowerCase().startsWith('text/') ||
        _textExtensions.contains(extensionOf(f.name));
    if (isText) {
      return f.size > maxTextPreviewBytes * 16
          ? PreviewKind.tooLarge
          : PreviewKind.text;
    }
    return PreviewKind.unsupported;
  }

  Future<FilePreview> open(FileRecord f) async {
    final kind = classify(f);
    if (kind == PreviewKind.unsupported || kind == PreviewKind.tooLarge) {
      return FilePreview._(kind, f);
    }
    final handle = _backend.startDownload(f.remote, expectedSize: f.size);
    final path = await handle.result;
    await _files.markOpened(f.id);
    Future<void> release() => _backend.releaseDownload(f.remote);
    if (kind == PreviewKind.image) {
      return FilePreview._(kind, f, path: path, release_: release);
    }
    try {
      final text = await _reader.readText(path, maxTextPreviewBytes);
      return FilePreview._(kind, f, text: text);
    } finally {
      // Text is fully read; the cache copy is no longer needed.
      await release();
    }
  }
}
