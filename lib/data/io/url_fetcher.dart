import 'dart:async';
import 'dart:io';

enum UrlFailure { badUrl, http, tooLarge, network }

class UrlFetchException implements Exception {
  const UrlFetchException(this.failure, [this.status]);
  final UrlFailure failure;
  final int? status;

  @override
  String toString() => 'UrlFetchException($failure, $status)';
}

/// Downloads a public http(s) link to a local file so it can be uploaded to
/// Drive. No cookies, no sign-in, nothing is kept after the upload starts.
class UrlFetcher {
  UrlFetcher({this.maxBytes = 2000 * 1024 * 1024, HttpClient? client})
    : _client = client;

  final int maxBytes;
  final HttpClient? _client;

  static Uri? parse(String text) {
    final uri = Uri.tryParse(text.trim());
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    return uri;
  }

  /// File name from Content-Disposition, else the last path segment, else
  /// "download". Never contains a path separator.
  static String fileNameFor(Uri uri, String? contentDisposition) {
    String? name;
    final cd = contentDisposition;
    if (cd != null) {
      final star = RegExp(
        r"filename\*\s*=\s*[^']*'[^']*'([^;]+)",
      ).firstMatch(cd);
      final plain = RegExp(r'filename\s*=\s*"?([^";]+)"?').firstMatch(cd);
      final raw = star?.group(1) ?? plain?.group(1);
      if (raw != null) {
        try {
          name = Uri.decodeComponent(raw.trim());
        } on Object {
          name = raw.trim();
        }
      }
    }
    if (name == null || name.isEmpty) {
      final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      name = segs.isEmpty ? null : segs.last;
    }
    name = (name ?? '')
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_')
        .trim();
    if (name.isEmpty || name == '.' || name == '..') return 'download';
    return name.length > 150 ? name.substring(name.length - 150) : name;
  }

  /// Saves the link into [dir] and returns the file path.
  Future<String> download(
    Uri uri,
    Directory dir, {
    void Function(int received, int? total)? onProgress,
  }) async {
    if (parse(uri.toString()) == null) {
      throw const UrlFetchException(UrlFailure.badUrl);
    }
    final client = _client ?? HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    File? out;
    try {
      final request = await client.getUrl(uri);
      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        throw UrlFetchException(UrlFailure.http, response.statusCode);
      }
      final length = response.contentLength < 0 ? null : response.contentLength;
      if (length != null && length > maxBytes) {
        await response.drain<void>();
        throw const UrlFetchException(UrlFailure.tooLarge);
      }
      await dir.create(recursive: true);
      final slot = await dir.createTemp('u');
      final name = fileNameFor(
        uri,
        response.headers.value('content-disposition'),
      );
      out = File('${slot.path}/$name');
      final sink = out.openWrite();
      var received = 0;
      try {
        await for (final chunk in response) {
          received += chunk.length;
          if (received > maxBytes) {
            throw const UrlFetchException(UrlFailure.tooLarge);
          }
          sink.add(chunk);
          onProgress?.call(received, length);
        }
      } finally {
        await sink.close();
      }
      return out.path;
    } on UrlFetchException {
      await _remove(out);
      rethrow;
    } on Object {
      await _remove(out);
      throw const UrlFetchException(UrlFailure.network);
    } finally {
      if (_client == null) client.close(force: true);
    }
  }

  static Future<void> _remove(File? f) async {
    try {
      if (f != null && await f.exists()) await f.parent.delete(recursive: true);
    } on Object {
      // Left for the start-up clean-up.
    }
  }
}
