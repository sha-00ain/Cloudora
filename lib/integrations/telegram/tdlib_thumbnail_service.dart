import 'dart:async';
import 'dart:collection';

import '../../domain/index/index_models.dart';
import '../../domain/preview/thumbnail_service.dart';
import 'td_transport.dart';

/// Fetches the small thumbnail Telegram stores with a document (not the file
/// itself). At most [maxParallel] requests run at once; results are remembered
/// for the session.
class TdlibThumbnailService implements ThumbnailService {
  TdlibThumbnailService(this._request, {this.maxParallel = 3});

  final TdLongRequest _request;
  final int maxParallel;
  final _done = <RemoteKey, Future<String?>>{};
  final _waiting = Queue<Completer<void>>();
  var _running = 0;

  @override
  Future<String?> pathFor(FileRecord file) =>
      _done.putIfAbsent(file.remote, () => _fetch(file.remote));

  Future<String?> _fetch(RemoteKey key) async {
    await _acquire();
    try {
      final message = await _request(<String, dynamic>{
        '@type': 'getMessage',
        'chat_id': key.chatId,
        'message_id': key.messageId,
      });
      final content = message['content'];
      final document = content is Map && content['@type'] == 'messageDocument'
          ? content['document']
          : null;
      final thumb = document is Map ? document['thumbnail'] : null;
      final file = thumb is Map ? thumb['file'] : null;
      final id = file is Map && file['id'] is int ? file['id'] as int : null;
      if (id == null) return null;
      final result = await _request(<String, dynamic>{
        '@type': 'downloadFile',
        'file_id': id,
        'priority': 1,
        'offset': 0,
        'limit': 0,
        'synchronous': true,
      }, timeout: const Duration(seconds: 30));
      final local = result['local'];
      final path = local is Map && local['path'] is String
          ? local['path'] as String
          : '';
      final complete =
          local is Map && local['is_downloading_completed'] == true;
      return complete && path.isNotEmpty ? path : null;
    } on Object {
      // ignore: unawaited_futures
      _done.remove(key); // allow a retry later
      return null;
    } finally {
      _release();
    }
  }

  Future<void> _acquire() {
    if (_running < maxParallel) {
      _running++;
      return Future<void>.value();
    }
    final c = Completer<void>();
    _waiting.add(c);
    return c.future;
  }

  void _release() {
    if (_waiting.isNotEmpty) {
      _waiting.removeFirst().complete(); // hand the slot over
    } else {
      _running--;
    }
  }
}
