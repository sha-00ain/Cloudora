import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../../domain/index/index_models.dart';
import '../../domain/preview/media_streamer.dart';
import '../../domain/preview/share_source.dart';
import 'tdlib_share_source.dart';
import 'td_transport.dart';

/// Parses an HTTP `Range` header for a resource of [size] bytes.
/// Returns `(start, end)` (inclusive), `null` when there is no usable header
/// (serve everything), or throws [FormatException] when it cannot be satisfied.
(int, int)? parseByteRange(String? header, int size) {
  if (header == null) return null;
  final m = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header.trim());
  if (m == null) return null; // multi-range or junk: ignore, send it all
  final a = m.group(1)!;
  final b = m.group(2)!;
  if (a.isEmpty && b.isEmpty) return null;
  int start;
  int end;
  if (a.isEmpty) {
    final n = int.parse(b); // last n bytes
    if (n == 0) throw const FormatException('unsatisfiable');
    start = max(0, size - n);
    end = size - 1;
  } else {
    start = int.parse(a);
    end = b.isEmpty ? size - 1 : min(int.parse(b), size - 1);
  }
  if (start >= size || start > end) {
    throw const FormatException('unsatisfiable');
  }
  return (start, end);
}

/// [MediaStreamer] over TDLib: serves the file on `127.0.0.1` (random port,
/// unguessable path) and asks TDLib to download from whatever offset the
/// player requests. Only the newest request is served, so a seek replaces the
/// previous read instead of fighting it.
class TdlibMediaStreamer implements MediaStreamer, ShareSourceProvider {
  TdlibMediaStreamer(this._request);

  final TdLongRequest _request;

  @override
  Future<ShareSource> openShare(List<FileRecord> parts) =>
      TdlibShareSources(_request).openShare(parts);

  @override
  Future<ShareSource> openShareFile(
    int fileId, {
    required int size,
    required String mime,
  }) =>
      TdlibShareSources(_request).openShareFile(fileId, size: size, mime: mime);

  @override
  Future<MediaStream> open(FileRecord file) async {
    final message = await _request(<String, dynamic>{
      '@type': 'getMessage',
      'chat_id': file.remote.chatId,
      'message_id': file.remote.messageId,
    });
    final content = message['content'];
    final document = content is Map && content['@type'] == 'messageDocument'
        ? content['document']
        : null;
    final inner = document is Map ? document['document'] : null;
    final id = inner is Map && inner['id'] is int ? inner['id'] as int : null;
    final size = inner is Map && inner['size'] is int
        ? inner['size'] as int
        : 0;
    if (id == null || size <= 0) {
      throw StateError('Message has no streamable document');
    }
    final mime = document is Map && document['mime_type'] is String
        ? document['mime_type'] as String
        : 'application/octet-stream';
    final session = _Session(_request, id, size, mime, deleteOnClose: true);
    await session.start();
    return session;
  }

  /// Streams a chat attachment by its TDLib file id. The cached copy is kept
  /// (the user may have downloaded it); only an unfinished download is
  /// cancelled when the player closes.
  Future<MediaStream> openFileId(
    int fileId, {
    required int size,
    required String mime,
  }) async {
    if (size <= 0) throw StateError('Unknown size, cannot stream');
    final session = _Session(
      _request,
      fileId,
      size,
      mime,
      deleteOnClose: false,
    );
    await session.start();
    return session;
  }
}

class _Session implements MediaStream {
  _Session(
    this._request,
    this._fileId,
    this._size,
    this._mime, {
    required this.deleteOnClose,
  });

  final bool deleteOnClose;

  final TdLongRequest _request;
  final int _fileId;
  final int _size;
  final String _mime;
  late final HttpServer _server;
  final _token = _newToken();
  var _generation = 0;
  var _closed = false;

  static String _newToken() {
    final r = Random.secure();
    return List.generate(
      16,
      (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  @override
  String get url => 'http://127.0.0.1:${_server.port}/$_token';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen(_handle, onError: (Object _) {});
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      if (req.uri.path != '/$_token') {
        res.statusCode = HttpStatus.notFound;
        await res.close();
        return;
      }
      if (req.method != 'GET' && req.method != 'HEAD') {
        res.statusCode = HttpStatus.methodNotAllowed;
        await res.close();
        return;
      }
      (int, int)? range;
      try {
        range = parseByteRange(
          req.headers.value(HttpHeaders.rangeHeader),
          _size,
        );
      } on FormatException {
        res.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        res.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$_size');
        await res.close();
        return;
      }
      final start = range?.$1 ?? 0;
      final end = range?.$2 ?? _size - 1;
      res.statusCode = range == null
          ? HttpStatus.ok
          : HttpStatus.partialContent;
      res.headers
        ..set(HttpHeaders.contentTypeHeader, _mime)
        ..set(HttpHeaders.acceptRangesHeader, 'bytes');
      res.contentLength = end - start + 1;
      if (range != null) {
        res.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/$_size',
        );
      }
      if (req.method == 'HEAD') {
        await res.close();
        return;
      }
      final mine = ++_generation;
      await _pump(res, start, end, mine);
      await res.close();
    } on Object {
      // The player went away (seek, close): nothing to report.
      try {
        await res.close();
      } on Object {
        // already closed
      }
    }
  }

  Future<void> _pump(HttpResponse res, int start, int end, int mine) async {
    var pos = start;
    int? requestedAt;
    var idleSince = DateTime.now();
    while (pos <= end && !_closed && mine == _generation) {
      final info = await _request(<String, dynamic>{
        '@type': 'getFile',
        'file_id': _fileId,
      });
      final local = info['local'];
      final map = local is Map ? local : const <String, dynamic>{};
      final path = map['path'] is String ? map['path'] as String : '';
      final done = map['is_downloading_completed'] == true;
      final offset = map['download_offset'] is int
          ? map['download_offset'] as int
          : 0;
      final prefix = map['downloaded_prefix_size'] is int
          ? map['downloaded_prefix_size'] as int
          : 0;
      final readableFrom = done ? 0 : offset;
      final readableTo = done ? _size : offset + prefix;

      if (path.isNotEmpty && pos >= readableFrom && pos < readableTo) {
        final n = min(256 * 1024, min(readableTo - pos, end - pos + 1));
        final bytes = await _readAt(path, pos, n);
        if (bytes.isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          continue;
        }
        res.add(bytes);
        await res.flush();
        pos += bytes.length;
        idleSince = DateTime.now();
        continue;
      }
      if (requestedAt != pos) {
        requestedAt = pos;
        await _request(<String, dynamic>{
          '@type': 'downloadFile',
          'file_id': _fileId,
          'priority': 32,
          'offset': pos,
          'limit': 0,
          'synchronous': false,
        });
      }
      if (DateTime.now().difference(idleSince) > const Duration(seconds: 90)) {
        throw TimeoutException('No data from Telegram');
      }
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
  }

  /// Reads from TDLib's cache file; falls back to `readFilePart` if the OS
  /// does not let us open a file TDLib is still writing.
  Future<Uint8List> _readAt(String path, int pos, int count) async {
    try {
      final raf = await File(path).open();
      try {
        await raf.setPosition(pos);
        return await raf.read(count);
      } finally {
        await raf.close();
      }
    } on FileSystemException {
      final part = await _request(<String, dynamic>{
        '@type': 'readFilePart',
        'file_id': _fileId,
        'offset': pos,
        'count': count,
      });
      final data = part['data'];
      return data is String ? base64Decode(data) : Uint8List(0);
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _server.close(force: true);
    try {
      await _request(<String, dynamic>{
        '@type': 'cancelDownloadFile',
        'file_id': _fileId,
        'only_if_pending': false,
      });
      if (deleteOnClose) {
        await _request(<String, dynamic>{
          '@type': 'deleteFile',
          'file_id': _fileId,
        });
      }
    } on Object {
      // Cache cleanup is best effort; "Storage and cache" can clear it later.
    }
  }
}
