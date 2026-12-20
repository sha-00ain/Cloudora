import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../../domain/index/index_models.dart';
import '../../domain/preview/share_source.dart';
import 'td_transport.dart';

/// The downloadable file inside a TDLib message content, for every kind of
/// attachment (document, photo, video, audio, animation, voice, video note).
({int id, int size, String mime})? contentFile(Object? content) {
  if (content is! Map) return null;
  Map<dynamic, dynamic>? file;
  String? mime;
  Map<dynamic, dynamic>? pick(Object? o) => o is Map ? o : null;
  switch (content['@type']) {
    case 'messageDocument':
      final d = pick(content['document']);
      file = pick(d?['document']);
      mime = d?['mime_type'] as String?;
    case 'messageVideo':
      final d = pick(content['video']);
      file = pick(d?['video']);
      mime = d?['mime_type'] as String? ?? 'video/mp4';
    case 'messageAudio':
      final d = pick(content['audio']);
      file = pick(d?['audio']);
      mime = d?['mime_type'] as String? ?? 'audio/mpeg';
    case 'messageAnimation':
      final d = pick(content['animation']);
      file = pick(d?['animation']);
      mime = d?['mime_type'] as String? ?? 'video/mp4';
    case 'messageVoiceNote':
      final d = pick(content['voice_note']);
      file = pick(d?['voice']);
      mime = d?['mime_type'] as String? ?? 'audio/ogg';
    case 'messageVideoNote':
      final d = pick(content['video_note']);
      file = pick(d?['video']);
      mime = 'video/mp4';
    case 'messagePhoto':
      final sizes = pick(content['photo'])?['sizes'];
      if (sizes is List && sizes.isNotEmpty) {
        Map<dynamic, dynamic>? best;
        for (final s in sizes) {
          if (s is Map &&
              (best == null ||
                  ((s['width'] as num?) ?? 0) >
                      ((best['width'] as num?) ?? 0))) {
            best = s;
          }
        }
        file = pick(best?['photo']);
      }
      mime = 'image/jpeg';
  }
  final id = file?['id'];
  final size = file?['size'];
  if (id is! int || size is! int || size <= 0) return null;
  return (id: id, size: size, mime: mime ?? 'application/octet-stream');
}

/// Opens [ShareSource]s over TDLib.
class TdlibShareSources implements ShareSourceProvider {
  TdlibShareSources(this._request);

  final TdLongRequest _request;

  @override
  Future<ShareSource> openShare(List<FileRecord> parts) async {
    final files = <_TdFile>[];
    var mime = 'application/octet-stream';
    for (final f in parts) {
      final message = await _request(<String, dynamic>{
        '@type': 'getMessage',
        'chat_id': f.remote.chatId,
        'message_id': f.remote.messageId,
      });
      final c = contentFile(message['content']);
      if (c == null) throw StateError('This message has no downloadable file');
      if (files.isEmpty) mime = c.mime;
      files.add(_TdFile(_request, c.id, c.size));
    }
    if (files.isEmpty) throw StateError('Nothing to share');
    if (files.length > 1) mime = 'application/octet-stream';
    final s = _Source(files, mime);
    await s.start();
    return s;
  }

  @override
  Future<ShareSource> openShareFile(
    int fileId, {
    required int size,
    required String mime,
  }) async {
    if (size <= 0) throw StateError('Unknown size');
    final s = _Source([_TdFile(_request, fileId, size)], mime);
    await s.start();
    return s;
  }
}

class _Source implements ShareSource {
  _Source(this._files, this.mime);

  final List<_TdFile> _files;
  @override
  final String mime;

  @override
  int get size => _files.fold(0, (n, f) => n + f.size);

  Future<void> start() async {
    // Download in order from the first part; later parts start when needed.
    await _files.first.begin();
  }

  @override
  Stream<List<int>> read(int start, int end) async* {
    var offset = 0;
    for (final f in _files) {
      final fs = offset;
      final fe = offset + f.size - 1;
      offset += f.size;
      if (end < fs || start > fe) continue;
      final from = max(start, fs) - fs;
      final to = min(end, fe) - fs;
      await f.begin();
      yield* f.read(from, to);
    }
  }

  @override
  Future<void> close() async {
    for (final f in _files) {
      await f.release();
    }
  }
}

/// One TDLib file. Several readers may read different ranges at once.
class _TdFile {
  _TdFile(this._request, this.id, this.size);

  static final _users = <int, int>{};
  static final _startedByUs = <int>{};

  final TdLongRequest _request;
  final int id;
  final int size;
  bool _begun = false;
  bool _released = false;

  Future<void> begin() async {
    if (_begun) return;
    _begun = true;
    _users[id] = (_users[id] ?? 0) + 1;
    final info = await _request(<String, dynamic>{
      '@type': 'getFile',
      'file_id': id,
    });
    final local = info['local'];
    final done = local is Map && local['is_downloading_completed'] == true;
    if (done) return;
    _startedByUs.add(id);
    await _download(0);
  }

  Future<void> _download(int offset) => _request(<String, dynamic>{
    '@type': 'downloadFile',
    'file_id': id,
    'priority': 16,
    'offset': offset,
    'limit': 0,
    'synchronous': false,
  });

  Stream<List<int>> read(int start, int end) async* {
    var pos = start;
    var idleSince = DateTime.now();
    var lastReadable = -1;
    var restarted = false;
    while (pos <= end && !_released) {
      final info = await _request(<String, dynamic>{
        '@type': 'getFile',
        'file_id': id,
      });
      final local = info['local'];
      final m = local is Map ? local : const <String, dynamic>{};
      final path = m['path'] is String ? m['path'] as String : '';
      final done = m['is_downloading_completed'] == true;
      final active = m['is_downloading_active'] == true;
      final offset = m['download_offset'] is int
          ? m['download_offset'] as int
          : 0;
      final prefix = m['downloaded_prefix_size'] is int
          ? m['downloaded_prefix_size'] as int
          : 0;
      final from = done ? 0 : offset;
      final to = done ? size : offset + prefix;
      if (path.isNotEmpty && pos >= from && pos < to) {
        final n = min(512 * 1024, min(to - pos, end - pos + 1));
        final bytes = await _readAt(path, pos, n);
        if (bytes.isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          continue;
        }
        yield bytes;
        pos += bytes.length;
        idleSince = DateTime.now();
        restarted = false;
        continue;
      }
      if (to != lastReadable) {
        lastReadable = to;
        idleSince = DateTime.now();
      }
      // Stalled or the reader is ahead of the sequential download: ask
      // Telegram to continue from where this reader is.
      final waited = DateTime.now().difference(idleSince);
      if (!active && !restarted ||
          waited > const Duration(seconds: 20) && !restarted) {
        restarted = true;
        await _download(pos);
      }
      if (waited > const Duration(seconds: 120)) {
        throw TimeoutException('No data from Telegram');
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }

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
        'file_id': id,
        'offset': pos,
        'count': count,
      });
      final data = part['data'];
      return data is String ? base64Decode(data) : Uint8List(0);
    }
  }

  Future<void> release() async {
    if (!_begun || _released) return;
    _released = true;
    final left = (_users[id] ?? 1) - 1;
    if (left > 0) {
      _users[id] = left;
      return;
    }
    _users.remove(id);
    try {
      if (_startedByUs.remove(id)) {
        await _request(<String, dynamic>{
          '@type': 'cancelDownloadFile',
          'file_id': id,
          'only_if_pending': false,
        });
        await _request(<String, dynamic>{'@type': 'deleteFile', 'file_id': id});
      }
    } on Object {
      // Cache cleanup is best effort.
    }
  }
}
