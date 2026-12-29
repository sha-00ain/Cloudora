import '../index/index_models.dart';
import '../index/index_repositories.dart';
import '../index/file_categories.dart';
import '../transfers/transfer_ports.dart';
import 'media_streamer.dart';
import 'share_source.dart';

const int maxImagePreviewBytes = 25 * 1024 * 1024;
const int maxTextPreviewBytes = 256 * 1024;

const _externalExtensions = {
  'doc',
  'docx',
  'xls',
  'xlsx',
  'ppt',
  'pptx',
  'odt',
  'ods',
  'odp',
  'rtf',
  'epub',
};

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

/// [video], [audio] and [pdf] are shown by in-app viewers. [external] files
/// (Office documents, epub) are handed to the system's default app.
enum PreviewKind {
  image,
  text,
  video,
  audio,
  pdf,
  external,
  unsupported,
  tooLarge,
}

/// Reads the beginning of a local text file. Implemented with dart:io in data/.
abstract interface class PreviewTextReader {
  Future<String> readText(String path, int maxBytes);
}

/// A prepared preview. Call [release] when the viewer closes.
final class FilePreview {
  FilePreview._(
    this.kind,
    this.file, {
    this.path,
    this.text,
    this.streamUrl,
    this.release_,
  });
  final PreviewKind kind;
  final FileRecord file;
  final String? path;
  final String? text;

  /// Local URL for video/audio that plays while it downloads.
  final String? streamUrl;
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
    MediaStreamer? streamer,
  }) : _streamer = streamer,
       _backend = backend,
       _files = files,
       _reader = reader;

  final TransferBackend _backend;
  final FileRepository _files;
  final PreviewTextReader _reader;
  final MediaStreamer? _streamer;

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
    if (cat == FileCategory.video) return PreviewKind.video;
    if (cat == FileCategory.audio) return PreviewKind.audio;
    if (extensionOf(f.name) == 'pdf') return PreviewKind.pdf;
    if (_externalExtensions.contains(extensionOf(f.name))) {
      return PreviewKind.external;
    }
    return PreviewKind.unsupported;
  }

  /// Downloads the file into Telegram's cache whatever its type, for code that
  /// needs the bytes (e.g. decrypting a vault file). Call [FilePreview.release]
  /// afterwards.
  Future<FilePreview> fetch(FileRecord f) async {
    final handle = _backend.startDownload(f.remote, expectedSize: f.size);
    final path = await handle.result;
    return FilePreview._(
      PreviewKind.unsupported,
      f,
      path: path,
      release_: () => _backend.releaseDownload(f.remote),
    );
  }

  /// A streaming handle for [f] (used by download links), or null when this
  /// build cannot stream.
  Future<MediaStream?> openStream(FileRecord f) async => _streamer?.open(f);

  /// A download source for [f] (all numbered parts together when [f] is one
  /// part of a split upload), for every file type. Null when unsupported.
  Future<ShareSource?> openShare(FileRecord f) async {
    final Object? s = _streamer;
    if (s is! ShareSourceProvider) return null;
    final all = await _files.all();
    return s.openShare(shareParts(f, all));
  }

  Future<FilePreview> open(FileRecord f) async {
    final kind = classify(f);
    if (kind == PreviewKind.unsupported || kind == PreviewKind.tooLarge) {
      return FilePreview._(kind, f);
    }
    final streamer = _streamer;
    if (streamer != null &&
        (kind == PreviewKind.video || kind == PreviewKind.audio)) {
      final stream = await streamer.open(f);
      await _files.markOpened(f.id);
      return FilePreview._(
        kind,
        f,
        streamUrl: stream.url,
        release_: stream.close,
      );
    }
    final handle = _backend.startDownload(f.remote, expectedSize: f.size);
    final path = await handle.result;
    await _files.markOpened(f.id);
    Future<void> release() => _backend.releaseDownload(f.remote);
    if (kind == PreviewKind.image ||
        kind == PreviewKind.video ||
        kind == PreviewKind.audio ||
        kind == PreviewKind.pdf) {
      // Viewers read the cached copy; it is released when they close.
      return FilePreview._(kind, f, path: path, release_: release);
    }
    if (kind == PreviewKind.external) {
      // The other app reads the cached copy, so it is NOT released here;
      // "Storage and cache" clears it later.
      return FilePreview._(kind, f, path: path);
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
