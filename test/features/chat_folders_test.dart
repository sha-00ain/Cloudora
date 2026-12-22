import 'package:cloudora/domain/chat/chat_gateway.dart';
import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/chat/chat_list_controller.dart';
import 'package:cloudora/integrations/telegram/tdlib_chat_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_chat_gateway.dart';

void main() {
  group('mapChatFolders', () {
    test('reads the current and the older name shapes, skips unnamed', () {
      final folders = mapChatFolders([
        {
          'id': 3,
          'name': {
            'text': {'text': 'Work'},
          },
        },
        {'id': 4, 'title': 'Family'},
        {
          'id': 5,
          'name': {
            'text': {'text': '  '},
          },
        },
        {'name': 'no id'},
      ]);
      expect(folders.map((f) => (f.id, f.title)).toList(), [
        (3, 'Work'),
        (4, 'Family'),
      ]);
      expect(mapChatFolders(null), isEmpty);
    });
  });

  group('ChatListController folders', () {
    late FakeChatGateway g;
    late ChatListController c;

    setUp(() async {
      g = FakeChatGateway()
        ..chats = [summary(1, title: 'Ann'), summary(2, title: 'Bob')]
        ..folders = [
          const ChatFolder(id: 10, title: 'Work'),
          const ChatFolder(id: 11, title: 'Family'),
        ]
        ..folderChats[10] = [
          summary(2, title: 'Bob'),
          summary(9, title: 'Boss'),
        ];
      c = ChatListController(g);
      await c.start();
    });

    tearDown(() => c.dispose());

    test('folders are taken from the gateway', () {
      expect(c.folders.map((f) => f.title), ['Work', 'Family']);
      expect(c.chats.map((x) => x.title).toSet(), {'Ann', 'Bob'});
    });

    test('selecting a folder shows its chats in Telegram order', () async {
      await c.selectFolder(10);
      expect(g.folderLoads, [10]);
      expect(c.chats.map((x) => x.title), ['Bob', 'Boss']);
      c.setQuery('bo');
      expect(c.chats.map((x) => x.title), ['Bob', 'Boss']);
      c.setQuery('boss');
      expect(c.chats.map((x) => x.title), ['Boss']);

      await c.selectFolder(null);
      c.setQuery('');
      expect(c.chats.map((x) => x.title).toSet(), {'Ann', 'Bob'});
    });

    test('a failing folder load shows an error, not stale chats', () async {
      final failing = _FailingFolders();
      final c2 = ChatListController(failing);
      await c2.start();
      await c2.selectFolder(10);
      expect(c2.folderStatus, ChatListStatus.error);
      expect(c2.chats, isEmpty);
      c2.dispose();
    });

    test('deleting the open folder returns to all chats', () async {
      await c.selectFolder(10);
      g.controller.add(
        const ChatFoldersChanged([ChatFolder(id: 11, title: 'Family')]),
      );
      await Future<void>.delayed(Duration.zero);
      expect(c.selectedFolderId, isNull);
      expect(c.folders.map((f) => f.id), [11]);
    });

    test('a chat update refreshes the folder row', () async {
      await c.selectFolder(10);
      g.controller.add(ChatChanged(summary(2, title: 'Bob renamed')));
      await Future<void>.delayed(Duration.zero);
      expect(c.chats.first.title, 'Bob renamed');
    });
  });
}

class _FailingFolders extends FakeChatGateway {
  @override
  List<ChatFolder> get folders => const [ChatFolder(id: 10, title: 'Work')];

  @override
  Future<List<ChatSummary>> loadFolderChats(int folderId) async =>
      throw StateError('offline');
}
