import 'dart:async';

import '../../domain/index/index_models.dart';
import '../../domain/transfers/transfer_models.dart';
import '../../domain/transfers/transfer_ports.dart';
import 'td_transport.dart';
import 'tdlib_remote_index_source.dart';

/// Maps a TDLib error (or a Dart exception) to a [TransferFailure].
/// Request/field names in this file were checked against td_api.tl of the
/// pinned TDLib commit.
TransferFailure mapTransferError(Object error) {
  if (error is TransferFailure) return error;
  if (error is TimeoutException) {
    return const TransferFailure(TransferFailureKind.network, 'Timed out');
  }
  if (error is TdError) {
    final text = error.message;
    final lower = text.toLowerCase();
    if (error.code == 429 || lower.contains('flood_wait')) {
      final m = RegExp(r'(\d+)').firstMatch(text);
      final seconds = m == null ? null : int.tryParse(m.group(1)!);
      return TransferFailure(
        TransferFailureKind.rateLimited,
        text,
        seconds == null ? null : Duration(seconds: seconds),
      );
    }
    if (lower.contains('no space') || lower.contains('disk')) {
      return TransferFailure(TransferFailureKind.storage, text);
    }
    if (lower.contains('message not found') ||
        lower.contains('message_id_invalid') ||
        (error.code == 404)) {
      return TransferFailure(TransferFailureKind.remoteMissing, text);
    }
    if (error.code >= 500 ||
        lower.contains('timeout') ||
        lower.contains('network') ||
        lower.contains('connection')) {
      return TransferFailure(TransferFailureKind.network, text);
    }
    if (lower.contains("can't open") ||
        lower.contains('cannot open') ||
        lower.contains('no such file') ||
        lower.contains('permission denied')) {
      return TransferFailure(TransferFailureKind.localFile, text);
    }
    if (error.code == 400 || error.code == 401 || error.code == 403) {
      return TransferFailure(TransferFailureKind.rejected, text);
    }
  }
  return TransferFailure(
    TransferFailureKind.unknown,
    error.runtimeType.toString(),
  );
}

/// [TransferBackend] over TDLib.
///
/// * Uploads: `sendMessage` with a local path. TDLib streams the file from
///   disk itself; Dart never reads its bytes. Progress comes from `updateFile`,
///   the outcome from `updateMessageSendSucceeded` / `updateMessageSendFailed`.
/// * Cancelling an upload deletes the not-yet-sent local message (the only way
///   TDLib offers); it can never touch a message that already reached Telegram
///   because that message has a different id.
/// * Downloads: `downloadFile` (synchronous, long timeout) into TDLib's cache;
///   [releaseDownload] frees that cache after the manager copied the file.
class TdlibTransferBackend implements TransferBackend {
  /// Optional hook (set by the app): makes a JPEG frame for a local video so
  /// the uploaded Drive file has a thumbnail before it is ever downloaded.
  static Future<String?> Function(String path)? videoThumbnail;

  TdlibTransferBackend({
    required TdLongRequest request,
    required Stream<Map<String, dynamic>> updates,
    this.downloadTimeout = const Duration(hours: 12),
  }) : _request = request,
       _updates = updates;

  final TdLongRequest _request;
  final Stream<Map<String, dynamic>> _updates;
  final Duration downloadTimeout;
  final _fileIds = <RemoteKey, int>{};

  @override
  TransferHandle<UploadedFile> startUpload(UploadRequest request) =>
      _TdUpload(_request, _updates, request);

  @override
  TransferHandle<String> startDownload(RemoteKey key, {int expectedSize = 0}) =>
      _TdDownload(
        _request,
        _updates,
        key,
        downloadTimeout,
        (id) => _fileIds[key] = id,
      );

  @override
  Future<void> releaseDownload(RemoteKey key) async {
    final id = _fileIds.remove(key);
    if (id == null) return;
    await _request(<String, dynamic>{'@type': 'deleteFile', 'file_id': id});
  }
}

int? _intOf(Object? v) => v is int ? v : null;

class _TdUpload implements TransferHandle<UploadedFile> {
  _TdUpload(this._request, Stream<Map<String, dynamic>> updates, this._req) {
    _sub = updates.listen(_onUpdate);
    unawaited(_start());
  }

  final TdLongRequest _request;
  final UploadRequest _req;
  late final StreamSubscription<Map<String, dynamic>> _sub;
  final _result = Completer<UploadedFile>();
  final _progress = StreamController<TransferProgress>.broadcast();
  final _buffered = <Map<String, dynamic>>[];

  int? _tempId;
  int? _fileId;
  var _cancelRequested = false;

  @override
  Stream<TransferProgress> get progress => _progress.stream;

  @override
  Future<UploadedFile> get result => _result.future;

  void _finish([Object? error, UploadedFile? value]) {
    if (_result.isCompleted) return;
    if (error != null) {
      _result.completeError(error);
    } else {
      _result.complete(value);
    }
    unawaited(_sub.cancel());
    unawaited(_progress.close());
  }

  static const _videoExt = {
    '.mp4',
    '.mkv',
    '.mov',
    '.webm',
    '.avi',
    '.m4v',
    '.3gp',
  };

  Future<Map<String, dynamic>?> _thumbnailInput() async {
    final make = TdlibTransferBackend.videoThumbnail;
    final path = _req.path;
    final dot = path.lastIndexOf('.');
    if (make == null ||
        dot < 0 ||
        !_videoExt.contains(path.substring(dot).toLowerCase())) {
      return null;
    }
    try {
      final thumb = await make(path);
      if (thumb == null) return null;
      return <String, dynamic>{
        '@type': 'inputThumbnail',
        'thumbnail': <String, dynamic>{
          '@type': 'inputFileLocal',
          'path': thumb,
        },
        'width': 320,
        'height': 320,
      };
    } on Object {
      return null; // the upload goes ahead without a thumbnail
    }
  }

  Future<void> _start() async {
    try {
      final thumbnail = await _thumbnailInput();
      final message = await _request(<String, dynamic>{
        '@type': 'sendMessage',
        'chat_id': _req.chatId,
        'input_message_content': <String, dynamic>{
          '@type': 'inputMessageDocument',
          'document': <String, dynamic>{
            '@type': 'inputDocument',
            'document': <String, dynamic>{
              '@type': 'inputFileLocal',
              'path': _req.path,
            },
            'disable_content_type_detection':
                true, // videos/audio/photos stay plain files
            if (thumbnail != null) 'thumbnail': thumbnail,
          },
          'caption': <String, dynamic>{
            '@type': 'formattedText',
            'text': _req.caption,
          },
        },
      });
      _tempId = _intOf(message['id']);
      final content = message['content'];
      if (content is Map && content['document'] is Map) {
        final doc = (content['document'] as Map)['document'];
        if (doc is Map) _fileId = _intOf(doc['id']);
      }
      if (_tempId == null) {
        _finish(const TransferFailure(TransferFailureKind.unknown, 'No id'));
        return;
      }
      if (_cancelRequested) {
        await _deleteUnsent();
        return;
      }
      for (final u in _buffered) {
        _onUpdate(u);
      }
      _buffered.clear();
    } on Object catch (e) {
      _finish(mapTransferError(e));
    }
  }

  void _onUpdate(Map<String, dynamic> u) {
    if (_result.isCompleted) return;
    final temp = _tempId;
    switch (u['@type']) {
      case 'updateFile':
        final file = u['file'];
        if (file is Map && _fileId != null && file['id'] == _fileId) {
          final remote = file['remote'];
          final done = remote is Map ? _intOf(remote['uploaded_size']) : null;
          final total = _intOf(file['size']) ?? 0;
          if (done != null && !_progress.isClosed) {
            _progress.add(TransferProgress(done, total));
          }
        }
      case 'updateMessageSendSucceeded':
        if (temp == null) {
          _buffered.add(u);
        } else if (u['old_message_id'] == temp) {
          final m = u['message'];
          final parsed = m is Map<String, dynamic>
              ? parseDocumentMessage(_req.chatId, m)
              : null;
          if (parsed == null) {
            _finish(
              const TransferFailure(
                TransferFailureKind.unknown,
                'Unexpected sent message',
              ),
            );
          } else {
            _finish(null, parsed);
          }
        }
      case 'updateMessageSendFailed':
        if (temp == null) {
          _buffered.add(u);
        } else if (u['old_message_id'] == temp) {
          final e = u['error'];
          final code = e is Map ? _intOf(e['code']) ?? 0 : 0;
          final text = e is Map && e['message'] is String
              ? e['message'] as String
              : '';
          _finish(mapTransferError(TdError(code, text)));
        }
      case 'updateDeleteMessages':
        final ids = u['message_ids'];
        if (_cancelRequested &&
            temp != null &&
            ids is List &&
            ids.contains(temp)) {
          _finish(const TransferCancelled());
        }
    }
  }

  Future<void> _deleteUnsent() async {
    final temp = _tempId;
    try {
      if (temp != null) {
        await _request(<String, dynamic>{
          '@type': 'deleteMessages',
          'chat_id': _req.chatId,
          'message_ids': <int>[temp],
          'revoke': false,
        });
      }
    } on Object {
      // The caller still treats the upload as cancelled; at worst the message
      // finishes sending and the next index refresh lists it.
    }
    _finish(const TransferCancelled());
  }

  @override
  Future<void> cancel() async {
    if (_result.isCompleted || _cancelRequested) return;
    _cancelRequested = true;
    if (_tempId != null) await _deleteUnsent();
  }
}

class _TdDownload implements TransferHandle<String> {
  _TdDownload(
    this._request,
    Stream<Map<String, dynamic>> updates,
    this._key,
    this._timeout,
    this._rememberFileId,
  ) {
    _sub = updates.listen(_onUpdate);
    unawaited(_start());
  }

  final TdLongRequest _request;
  final RemoteKey _key;
  final Duration _timeout;
  final void Function(int) _rememberFileId;
  late final StreamSubscription<Map<String, dynamic>> _sub;
  final _result = Completer<String>();
  final _progress = StreamController<TransferProgress>.broadcast();
  int? _fileId;
  var _cancelRequested = false;

  @override
  Stream<TransferProgress> get progress => _progress.stream;

  @override
  Future<String> get result => _result.future;

  void _finish([Object? error, String? value]) {
    if (_result.isCompleted) return;
    if (error != null) {
      _result.completeError(error);
    } else {
      _result.complete(value);
    }
    unawaited(_sub.cancel());
    unawaited(_progress.close());
  }

  void _onUpdate(Map<String, dynamic> u) {
    if (u['@type'] != 'updateFile' || _result.isCompleted) return;
    final file = u['file'];
    if (file is! Map || _fileId == null || file['id'] != _fileId) return;
    final local = file['local'];
    final done = local is Map ? _intOf(local['downloaded_size']) : null;
    final total = _intOf(file['size']) ?? _intOf(file['expected_size']) ?? 0;
    if (done != null && !_progress.isClosed) {
      _progress.add(TransferProgress(done, total));
    }
  }

  Future<void> _start() async {
    try {
      final message = await _request(<String, dynamic>{
        '@type': 'getMessage',
        'chat_id': _key.chatId,
        'message_id': _key.messageId,
      });
      final content = message['content'];
      // (Written in two steps: `x ? (y as Map?)?['k'] : null` parses `?[` as the
      // start of a conditional with a list literal and fails to compile.)
      final document = content is Map && content['@type'] == 'messageDocument'
          ? content['document']
          : null;
      final doc = document is Map ? document['document'] : null;
      final id = doc is Map ? _intOf(doc['id']) : null;
      if (id == null) {
        _finish(
          const TransferFailure(
            TransferFailureKind.remoteMissing,
            'Message has no document',
          ),
        );
        return;
      }
      _fileId = id;
      _rememberFileId(id);
      if (_cancelRequested) {
        _finish(const TransferCancelled());
        return;
      }
      final file = await _request(<String, dynamic>{
        '@type': 'downloadFile',
        'file_id': id,
        'priority': 16,
        'offset': 0,
        'limit': 0,
        'synchronous': true,
      }, timeout: _timeout);
      final local = file['local'];
      final path = local is Map && local['path'] is String
          ? local['path'] as String
          : '';
      final complete =
          local is Map && local['is_downloading_completed'] == true;
      if (complete && path.isNotEmpty) {
        _finish(null, path);
      } else {
        _finish(
          const TransferFailure(
            TransferFailureKind.network,
            'Download did not complete',
          ),
        );
      }
    } on Object catch (e) {
      _finish(
        _cancelRequested ? const TransferCancelled() : mapTransferError(e),
      );
    }
  }

  @override
  Future<void> cancel() async {
    if (_result.isCompleted || _cancelRequested) return;
    _cancelRequested = true;
    final id = _fileId;
    if (id != null) {
      try {
        await _request(<String, dynamic>{
          '@type': 'cancelDownloadFile',
          'file_id': id,
          'only_if_pending': false,
        });
      } on Object {
        // The download request itself will end; either way we report cancelled.
      }
      _finish(const TransferCancelled());
    }
  }
}
