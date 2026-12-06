import 'package:cloudora/data/db/cloudora_database.dart';
import 'package:cloudora/domain/index/caption_codec.dart';
import 'package:cloudora/domain/index/index_exceptions.dart';
import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/domain/index/index_reconciler.dart';
import 'package:cloudora/integrations/telegram/td_transport.dart';
import 'package:cloudora/integrations/telegram/tdlib_remote_index_source.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/index_harness.dart';

const int _chat = -1001234567890;

Map<String, dynamic> docMessage(
  int id, {
  String name = 'file.bin',
  String caption = '',
  int size = 100,
  Object? sendingState,
}) => <String, dynamic>{
  '@type': 'message',
  'id': id,
  'chat_id': _chat,
  'date': 1767225600,
  'sending_state': sendingState,
  'content': <String, dynamic>{
    '@type': 'messageDocument',
    'document': <String, dynamic>{
      '@type': 'document',
      'file_name': name,
      'mime_type': 'application/pdf',
      'document': <String, dynamic>{
        '@type': 'file',
        'id': id,
        'size': size,
        'remote': <String, dynamic>{'@type': 'remoteFile', 'unique_id': 'u$id'},
      },
    },
    'caption': <String, dynamic>{'@type': 'formattedText', 'text': caption},
  },
};

/// Scripted stand-in for the signed-in TDLib client.
class ScriptedTd {
  final List<Map<String, dynamic>> requests = [];
  bool chatExists = true;
  TdError? searchError;
  int searchErrorOnCall = 0; // 1-based; 0 = never
  List<List<Map<String, dynamic>>> pages = [];
  List<int> nexts = [];
  int createCalls = 0;
  int _searchCalls = 0;
  Map<String, Map<String, dynamic>> chats = {};
  List<int> searchChatIds = [];
  List<int> listedChatIds = [];

  Future<Map<String, dynamic>> call(Map<String, dynamic> request) async {
    requests.add(request);
    switch (request['@type']) {
      case 'getChat':
        final id = request['chat_id'] as int;
        if (chats.containsKey('$id')) return chats['$id']!;
        if (!chatExists) throw const TdError(400, 'Chat not found');
        return <String, dynamic>{
          '@type': 'chat',
          'id': id,
          'title': 'Cloudora',
        };
      case 'createNewSupergroupChat':
        createCalls++;
        return <String, dynamic>{
          '@type': 'chat',
          'id': _chat,
          'title': 'Cloudora',
        };
      case 'loadChats':
        throw const TdError(404, 'Not Found');
      case 'getChats':
        return <String, dynamic>{'@type': 'chats', 'chat_ids': listedChatIds};
      case 'searchChats':
      case 'searchChatsOnServer':
        return <String, dynamic>{'@type': 'chats', 'chat_ids': searchChatIds};
      case 'searchChatMessages':
        _searchCalls++;
        if (searchErrorOnCall == _searchCalls && searchError != null) {
          throw searchError!;
        }
        final i = _searchCalls - 1;
        return <String, dynamic>{
          '@type': 'foundChatMessages',
          'messages': i < pages.length ? pages[i] : <Object>[],
          'next_from_message_id': i < nexts.length ? nexts[i] : 0,
        };
    }
    throw StateError('Unexpected request ${request['@type']}');
  }
}

void main() {
  late ScriptedTd td;
  late CloudoraDatabase meta;
  late TdlibRemoteIndexSource source;

  setUp(() async {
    td = ScriptedTd();
    meta = CloudoraDatabase.inMemory();
    source = TdlibRemoteIndexSource(
      request: td.call,
      meta: meta,
      retryDelay: Duration.zero,
    );
    await meta.write(TdlibRemoteIndexSource.storageChatKey, '$_chat');
  });
  tearDown(() => meta.close());

  List<Map<String, dynamic>> range(int from, int to) => [
    for (var id = from; id >= to; id--) docMessage(id, name: 'f$id.bin'),
  ];

  test(
    'reads every page with the document filter and reports progress',
    () async {
      td.pages = [range(300, 201), range(200, 101), range(100, 51)];
      td.nexts = [200, 100, 0];
      final progress = <int>[];

      final listing = await source.listAll(onProgress: progress.add);

      expect(listing.complete, isTrue);
      expect(listing.chatId, _chat);
      expect(listing.files, hasLength(250));
      expect(progress, [100, 200, 250]);
      final searches = td.requests
          .where((r) => r['@type'] == 'searchChatMessages')
          .toList();
      expect(searches.map((r) => r['from_message_id']), [0, 200, 100]);
      for (final r in searches) {
        expect(r['chat_id'], _chat);
        expect(r['limit'], 100);
        expect(r['query'], '');
        expect((r['filter'] as Map)['@type'], 'searchMessagesFilterDocument');
      }
    },
  );

  test('parses name, size, MIME, caption and unique id', () async {
    td.pages = [
      [docMessage(7, name: 'plan.pdf', caption: 'hello', size: 4242)],
    ];
    final f = (await source.listAll()).files.single;
    expect(f.key, const RemoteKey(_chat, 7));
    expect(f.fileName, 'plan.pdf');
    expect(f.size, 4242);
    expect(f.mimeType, 'application/pdf');
    expect(f.caption, 'hello');
    expect(f.uniqueId, 'u7');
    expect(f.date, DateTime.utc(2026));
  });

  test('skips unsent messages and non-document content', () async {
    td.pages = [
      [
        docMessage(1),
        docMessage(
          2,
          sendingState: <String, dynamic>{
            '@type': 'messageSendingStatePending',
          },
        ),
        <String, dynamic>{
          '@type': 'message',
          'id': 3,
          'content': <String, dynamic>{'@type': 'messageText'},
        },
        <String, dynamic>{'@type': 'message', 'id': 4},
      ],
    ];
    final files = (await source.listAll()).files;
    expect(files.map((f) => f.key.messageId), [1]);
  });

  test('an empty chat is a complete, empty listing', () async {
    final l = await source.listAll();
    expect(l.files, isEmpty);
    expect(l.complete, isTrue);
  });

  test('a page without progress is reported as INCOMPLETE', () async {
    td.pages = [range(10, 6), range(5, 1)];
    td.nexts = [5, 5]; // the second page repeats from_message_id 5
    final l = await source.listAll();
    expect(l.complete, isFalse);
  });

  group('failures never yield a partial "complete" listing', () {
    test('no storage chat recorded', () async {
      final fresh = CloudoraDatabase.inMemory();
      addTearDown(fresh.close);
      final s = TdlibRemoteIndexSource(request: td.call, meta: fresh);
      await expectLater(
        s.listAll(),
        throwsA(isA<StorageChatMissingException>()),
      );
      expect(td.requests, isEmpty);
    });

    test('the chat no longer exists on Telegram', () async {
      td.chatExists = false;
      await expectLater(
        source.listAll(),
        throwsA(isA<StorageChatMissingException>()),
      );
      expect(td.createCalls, 0, reason: 'must never auto-create a new chat');
    });

    test('network error while checking the chat propagates', () async {
      td.chats = {};
      final failing = TdlibRemoteIndexSource(
        request: (r) async => throw const TdError(500, 'Timeout'),
        meta: meta,
      );
      await expectLater(failing.listAll(), throwsA(isA<TdError>()));
    });

    test('error on the second page propagates', () async {
      td.pages = [range(300, 201), range(200, 101)];
      td.nexts = [200, 0];
      td.searchError = const TdError(429, 'Too Many Requests: retry after 3');
      td.searchErrorOnCall = 2;
      await expectLater(source.listAll(), throwsA(isA<TdError>()));
    });

    test(
      'an error on a missing-file check cannot mark files missing',
      () async {
        final h = IndexHarness();
        addTearDown(h.dispose);
        final reconciler = IndexReconciler(folders: h.folders, files: h.files);
        await h.addFile('keep.txt', message: 1);
        td.searchError = const TdError(500, 'Timeout');
        td.searchErrorOnCall = 1;
        try {
          await reconciler.reconcile(await source.listAll());
        } on TdError {
          // expected: the reconciler never ran
        }
        expect((await h.files.all()).single.state, FileState.present);
      },
    );
  });

  group('storage chat creation', () {
    test('creates one private channel and remembers it', () async {
      final fresh = CloudoraDatabase.inMemory();
      addTearDown(fresh.close);
      final s = TdlibRemoteIndexSource(request: td.call, meta: fresh);

      final id = await s.createStorageChat();

      expect(id, _chat);
      expect(await s.storedChatId(), _chat);
      final create = td.requests.singleWhere(
        (r) => r['@type'] == 'createNewSupergroupChat',
      );
      expect(create['title'], 'Cloudora');
      expect(create['is_channel'], true);
      expect(create['is_forum'], false);
      expect(create['for_import'], false);
      expect(create['message_auto_delete_time'], 0);
    });

    test('calling it again reuses the reachable chat', () async {
      final again = await source.createStorageChat();
      expect(again, _chat);
      expect(td.createCalls, 0);
    });

    test('creates a replacement only when the recorded chat is gone', () async {
      td.chatExists = false;
      await source.createStorageChat();
      expect(td.createCalls, 1);
    });
  });

  group('adopting an existing channel after reinstall', () {
    test('discovers only channels titled Cloudora', () async {
      td.searchChatIds = [1, 2, 3];
      td.chats = {
        '1': {
          'id': 1,
          'title': 'Cloudora',
          'type': {'@type': 'chatTypeSupergroup', 'is_channel': true},
        },
        '2': {
          'id': 2,
          'title': 'Cloudora',
          'type': {'@type': 'chatTypeSupergroup', 'is_channel': false},
        },
        '3': {
          'id': 3,
          'title': 'Cloudora fans',
          'type': {'@type': 'chatTypeSupergroup', 'is_channel': true},
        },
      };
      final found = await source.discoverCandidates();
      expect(found.map((c) => c.chatId), [1]);
      // Discovery alone changes nothing.
      expect(await source.storedChatId(), _chat);
    });

    test(
      'finds channels in the chat list even when search finds nothing',
      () async {
        td.searchChatIds = [];
        td.chats = {
          '9': {
            'id': 9,
            'title': 'cloudora ',
            'type': {'@type': 'chatTypeSupergroup', 'is_channel': true},
          },
        };
        td.listedChatIds = [9];
        final found = await source.discoverCandidates();
        expect(found.map((c) => c.chatId), [9]);
        expect(source.lastDiscoveryCount, 1);
      },
    );

    test('adopt records the chat; an unavailable chat is refused', () async {
      await source.adoptStorageChat(555);
      expect(await source.storedChatId(), 555);
      td.chatExists = false;
      await expectLater(
        source.adoptStorageChat(556),
        throwsA(isA<StorageChatMissingException>()),
      );
      expect(await source.storedChatId(), 555);
    });
  });

  test(
    'read-only: only getChat and searchChatMessages are used for listing',
    () async {
      td.pages = [range(3, 1)];
      await source.listAll();
      final types = td.requests.map((r) => r['@type']).toSet();
      expect(types, {'getChat', 'searchChatMessages'});
    },
  );

  test(
    'end to end: Telegram listing -> reconciler -> folders and files',
    () async {
      td.pages = [
        [
          docMessage(3, name: 'b.txt'),
          docMessage(2, name: 'plan.pdf', caption: encodeCaption(['Work'])),
        ],
      ];
      final h = IndexHarness();
      addTearDown(h.dispose);
      final reconciler = IndexReconciler(folders: h.folders, files: h.files);

      final report = await reconciler.reconcile(await source.listAll());

      expect(report.added, 2);
      final work = await h.folders.ensurePath(['Work']);
      expect((await h.files.list(work)).single.name, 'plan.pdf');
      expect((await h.files.list(null)).single.name, 'b.txt');
    },
  );
}
