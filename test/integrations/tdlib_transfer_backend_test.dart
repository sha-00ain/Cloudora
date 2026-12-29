import 'dart:async';

import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/domain/transfers/transfer_models.dart';
import 'package:cloudora/integrations/telegram/td_transport.dart';
import 'package:cloudora/integrations/telegram/tdlib_transfer_backend.dart';
import 'package:flutter_test/flutter_test.dart';

const _chat = -1001;

Map<String, dynamic> _sentMessage(int id, {String name = 'a.bin'}) =>
    <String, dynamic>{
      '@type': 'message',
      'id': id,
      'date': 1767225600,
      'content': <String, dynamic>{
        '@type': 'messageDocument',
        'document': <String, dynamic>{
          'file_name': name,
          'mime_type': 'application/pdf',
          'document': <String, dynamic>{
            'id': 5,
            'size': 1000,
            'remote': <String, dynamic>{'unique_id': 'uniq'},
          },
        },
        'caption': <String, dynamic>{'text': 'cap'},
      },
    };

Map<String, dynamic> _pendingMessage(int tempId, {int fileId = 5}) =>
    <String, dynamic>{
      '@type': 'message',
      'id': tempId,
      'sending_state': <String, dynamic>{'@type': 'messageSendingStatePending'},
      'content': <String, dynamic>{
        '@type': 'messageDocument',
        'document': <String, dynamic>{
          'document': <String, dynamic>{'id': fileId},
        },
      },
    };

class _Td {
  final requests = <Map<String, dynamic>>[];
  final updates = StreamController<Map<String, dynamic>>.broadcast();
  final handlers =
      <String, FutureOr<Map<String, dynamic>> Function(Map<String, dynamic>)>{};
  Duration? lastTimeout;

  Future<Map<String, dynamic>> call(
    Map<String, dynamic> request, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    requests.add(request);
    lastTimeout = timeout;
    final handler = handlers[request['@type']];
    if (handler == null) return <String, dynamic>{'@type': 'ok'};
    return handler(request);
  }

  Iterable<Map<String, dynamic>> sent(String type) =>
      requests.where((r) => r['@type'] == type);

  void emit(Map<String, dynamic> update) => updates.add(update);
}

Future<void> _tick() => Future<void>.delayed(const Duration(milliseconds: 10));

Map<String, dynamic> _failed(int tempId, int code, String message) =>
    <String, dynamic>{
      '@type': 'updateMessageSendFailed',
      'old_message_id': tempId,
      'message': <String, dynamic>{'id': tempId + 1},
      'error': <String, dynamic>{'code': code, 'message': message},
    };

Map<String, dynamic> _succeeded(int tempId, int newId) => <String, dynamic>{
  '@type': 'updateMessageSendSucceeded',
  'old_message_id': tempId,
  'message': _sentMessage(newId),
};

void main() {
  late _Td td;
  late TdlibTransferBackend backend;
  setUp(() {
    td = _Td();
    td.handlers['sendMessage'] = (_) => _pendingMessage(900);
    backend = TdlibTransferBackend(
      request: td.call,
      updates: td.updates.stream,
    );
  });
  tearDown(() => td.updates.close());

  const upload = UploadRequest(
    chatId: _chat,
    path: '/in/a.bin',
    caption: 'cap',
  );

  group('upload', () {
    test('sends a local-path document with the caption', () async {
      final h = backend.startUpload(upload);
      await _tick();
      final m = td.sent('sendMessage').single;
      expect(m['chat_id'], _chat);
      final content = m['input_message_content'] as Map;
      expect(content['@type'], 'inputMessageDocument');
      expect((content['caption'] as Map)['text'], 'cap');
      final doc = content['document'] as Map;
      expect(doc['@type'], 'inputDocument');
      expect((doc['document'] as Map)['@type'], 'inputFileLocal');
      expect((doc['document'] as Map)['path'], '/in/a.bin');
      td.emit(_succeeded(900, 901));
      await h.result;
    });

    test('reports progress and completes with the sent message', () async {
      final h = backend.startUpload(upload);
      final seen = <TransferProgress>[];
      h.progress.listen(seen.add);
      await _tick();
      td.emit(<String, dynamic>{
        '@type': 'updateFile',
        'file': <String, dynamic>{
          'id': 5,
          'size': 1000,
          'remote': <String, dynamic>{'uploaded_size': 400},
        },
      });
      td.emit(<String, dynamic>{
        '@type': 'updateFile',
        'file': <String, dynamic>{
          'id': 99, // another file: ignored
          'size': 1,
          'remote': <String, dynamic>{'uploaded_size': 1},
        },
      });
      td.emit(_succeeded(900, 901));
      final file = await h.result;
      expect(seen.map((e) => (e.done, e.total)), [(400, 1000)]);
      expect(file.key, const RemoteKey(_chat, 901));
      expect(file.uniqueId, 'uniq');
      expect(file.size, 1000);
    });

    test('a video gets a thumbnail; other files and failures do not', () async {
      addTearDown(() => TdlibTransferBackend.videoThumbnail = null);
      TdlibTransferBackend.videoThumbnail = (p) async => '/tmp/t.jpg';
      final h = backend.startUpload(
        const UploadRequest(chatId: _chat, path: '/in/clip.MP4', caption: ''),
      );
      await _tick();
      final doc =
          ((td.sent('sendMessage').single['input_message_content']
                  as Map)['document'])
              as Map;
      expect((doc['thumbnail'] as Map)['@type'], 'inputThumbnail');
      expect(
        ((doc['thumbnail'] as Map)['thumbnail'] as Map)['path'],
        '/tmp/t.jpg',
      );
      td.emit(_succeeded(900, 901));
      await h.result;

      td.requests.clear();
      TdlibTransferBackend.videoThumbnail = (p) async => throw StateError('x');
      final h2 = backend.startUpload(
        const UploadRequest(chatId: _chat, path: '/in/clip.mp4', caption: ''),
      );
      await _tick();
      final doc2 =
          ((td.sent('sendMessage').single['input_message_content']
                  as Map)['document'])
              as Map;
      expect(doc2.containsKey('thumbnail'), isFalse);
      td.emit(_succeeded(900, 902));
      await h2.result;
    });

    test(
      'an outcome that arrives before the send response is not lost',
      () async {
        final response = Completer<Map<String, dynamic>>();
        td.handlers['sendMessage'] = (_) => response.future;
        final h = backend.startUpload(upload);
        await _tick();
        td.emit(_succeeded(900, 901));
        await _tick();
        response.complete(_pendingMessage(900));
        expect((await h.result).key.messageId, 901);
      },
    );

    test('updates for other messages are ignored', () async {
      final h = backend.startUpload(upload);
      await _tick();
      td.emit(_succeeded(123, 124));
      td.emit(_failed(123, 400, 'X'));
      td.emit(_succeeded(900, 901));
      expect((await h.result).key.messageId, 901);
    });

    test('Telegram refusing the file is a rejection', () async {
      final h = backend.startUpload(upload);
      final failure = expectLater(
        h.result,
        throwsA(
          isA<TransferFailure>().having(
            (e) => e.kind,
            'kind',
            TransferFailureKind.rejected,
          ),
        ),
      );
      await _tick();
      td.emit(_failed(900, 400, 'FILE_SIZE_INVALID'));
      await failure;
    });

    test('flood wait carries the delay', () async {
      final h = backend.startUpload(upload);
      final failure = expectLater(
        h.result,
        throwsA(
          isA<TransferFailure>()
              .having((e) => e.kind, 'kind', TransferFailureKind.rateLimited)
              .having(
                (e) => e.retryAfter,
                'retryAfter',
                const Duration(seconds: 5),
              ),
        ),
      );
      await _tick();
      td.emit(_failed(900, 429, 'Too Many Requests: retry after 5'));
      await failure;
    });

    test('an unreadable local file is a local-file failure', () async {
      td.handlers['sendMessage'] = (_) =>
          throw const TdError(400, "Can't open file");
      final h = backend.startUpload(upload);
      await expectLater(
        h.result,
        throwsA(
          isA<TransferFailure>().having(
            (e) => e.kind,
            'kind',
            TransferFailureKind.localFile,
          ),
        ),
      );
    });

    test('cancel deletes only the unsent message, without revoke', () async {
      final h = backend.startUpload(upload);
      final cancelled = expectLater(
        h.result,
        throwsA(isA<TransferCancelled>()),
      );
      await _tick();
      await h.cancel();
      await cancelled;
      final del = td.sent('deleteMessages').single;
      expect(del['chat_id'], _chat);
      expect(del['message_ids'], [900]);
      expect(del['revoke'], false);
    });

    test(
      'cancel before the send response still removes the unsent message',
      () async {
        final response = Completer<Map<String, dynamic>>();
        td.handlers['sendMessage'] = (_) => response.future;
        final h = backend.startUpload(upload);
        final cancelled = expectLater(
          h.result,
          throwsA(isA<TransferCancelled>()),
        );
        await _tick();
        await h.cancel();
        expect(td.sent('deleteMessages'), isEmpty);
        response.complete(_pendingMessage(900));
        await cancelled;
        expect(td.sent('deleteMessages').single['message_ids'], [900]);
      },
    );

    test('cancel after completion deletes nothing', () async {
      final h = backend.startUpload(upload);
      await _tick();
      td.emit(_succeeded(900, 901));
      await h.result;
      await h.cancel();
      expect(td.sent('deleteMessages'), isEmpty);
    });
  });

  group('download', () {
    void scriptDownload({
      bool complete = true,
      Completer<Map<String, dynamic>>? gate,
    }) {
      td.handlers['getMessage'] = (_) => _sentMessage(300);
      td.handlers['downloadFile'] = (_) async {
        if (gate != null) return gate.future;
        return <String, dynamic>{
          '@type': 'file',
          'id': 5,
          'local': <String, dynamic>{
            'path': complete ? '/cache/a.bin' : '',
            'is_downloading_completed': complete,
          },
        };
      };
    }

    test(
      'resolves the file id, downloads synchronously with a long timeout',
      () async {
        scriptDownload();
        final h = backend.startDownload(const RemoteKey(_chat, 300));
        expect(await h.result, '/cache/a.bin');
        expect(td.sent('getMessage').single['message_id'], 300);
        final d = td.sent('downloadFile').single;
        expect(d['file_id'], 5);
        expect(d['synchronous'], true);
        expect(d['offset'], 0);
        expect(d['limit'], 0);
        expect(td.lastTimeout!.inHours, greaterThanOrEqualTo(1));
      },
    );

    test('reports progress from updateFile', () async {
      final gate = Completer<Map<String, dynamic>>();
      scriptDownload(gate: gate);
      final h = backend.startDownload(const RemoteKey(_chat, 300));
      final seen = <TransferProgress>[];
      h.progress.listen(seen.add);
      await _tick();
      td.emit(<String, dynamic>{
        '@type': 'updateFile',
        'file': <String, dynamic>{
          'id': 5,
          'size': 1000,
          'local': <String, dynamic>{'downloaded_size': 250},
        },
      });
      await _tick();
      gate.complete(<String, dynamic>{
        'local': <String, dynamic>{
          'path': '/cache/a.bin',
          'is_downloading_completed': true,
        },
      });
      await h.result;
      expect(seen.map((e) => (e.done, e.total)), [(250, 1000)]);
    });

    test('a message that no longer exists is remote-missing', () async {
      td.handlers['getMessage'] = (_) =>
          throw const TdError(400, 'Message not found');
      final h = backend.startDownload(const RemoteKey(_chat, 300));
      await expectLater(
        h.result,
        throwsA(
          isA<TransferFailure>().having(
            (e) => e.kind,
            'kind',
            TransferFailureKind.remoteMissing,
          ),
        ),
      );
      expect(td.sent('downloadFile'), isEmpty);
    });

    test(
      'an incomplete download is reported as a retryable network failure',
      () async {
        scriptDownload(complete: false);
        final h = backend.startDownload(const RemoteKey(_chat, 300));
        await expectLater(
          h.result,
          throwsA(
            isA<TransferFailure>().having(
              (e) => e.autoRetryable,
              'autoRetryable',
              isTrue,
            ),
          ),
        );
      },
    );

    test('cancel calls cancelDownloadFile; a late error is ignored', () async {
      final gate = Completer<Map<String, dynamic>>();
      scriptDownload(gate: gate);
      final h = backend.startDownload(const RemoteKey(_chat, 300));
      final cancelled = expectLater(
        h.result,
        throwsA(isA<TransferCancelled>()),
      );
      await _tick();
      await h.cancel();
      await cancelled;
      final c = td.sent('cancelDownloadFile').single;
      expect(c['file_id'], 5);
      expect(c['only_if_pending'], false);
      gate.completeError(const TdError(500, 'Canceled'));
      await _tick(); // must not throw an unhandled error
    });

    test('releaseDownload deletes the cached file once', () async {
      scriptDownload();
      final key = const RemoteKey(_chat, 300);
      await backend.startDownload(key).result;
      await backend.releaseDownload(key);
      await backend.releaseDownload(key);
      expect(td.sent('deleteFile').single['file_id'], 5);
    });
  });

  group('mapTransferError', () {
    TransferFailureKind kindOf(Object e) => mapTransferError(e).kind;

    test('Telegram errors', () {
      expect(
        kindOf(const TdError(429, 'Too Many Requests: retry after 3')),
        TransferFailureKind.rateLimited,
      );
      expect(
        mapTransferError(const TdError(420, 'FLOOD_WAIT_12')).retryAfter,
        const Duration(seconds: 12),
      );
      expect(
        kindOf(const TdError(500, 'Internal')),
        TransferFailureKind.network,
      );
      expect(
        kindOf(const TdError(400, 'Connection lost')),
        TransferFailureKind.network,
      );
      expect(
        kindOf(const TdError(400, 'FILE_TOO_BIG')),
        TransferFailureKind.rejected,
      );
      expect(
        kindOf(const TdError(403, 'CHAT_WRITE_FORBIDDEN')),
        TransferFailureKind.rejected,
      );
      expect(
        kindOf(const TdError(400, 'No space left on device')),
        TransferFailureKind.storage,
      );
      expect(
        kindOf(const TdError(400, 'Message not found')),
        TransferFailureKind.remoteMissing,
      );
      expect(kindOf(const TdError(418, 'weird')), TransferFailureKind.unknown);
    });

    test('Dart errors', () {
      expect(kindOf(TimeoutException('x')), TransferFailureKind.network);
      expect(mapTransferError(StateError('secret')).message, 'StateError');
      const f = TransferFailure(TransferFailureKind.storage, 'm');
      expect(identical(mapTransferError(f), f), isTrue);
    });
  });
}
