import 'package:cloudora/domain/chat/chat_gateway.dart';
import 'package:cloudora/features/chat/chat_list_controller.dart';
import 'package:cloudora/features/chat/conversation_controller.dart';
import 'package:cloudora/features/settings/settings_controller.dart';
import 'package:cloudora/features/settings/settings_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';

class _Store implements SettingsStore {
  Map<String, Object?> data = {};

  @override
  Future<Map<String, Object?>> load() async => data;

  @override
  Future<void> save(Map<String, Object?> values) async => data = Map.of(values);
}

void main() {
  group('chat list', () {
    late FakeChatGateway g;

    setUp(() {
      g = FakeChatGateway()
        ..chats = [
          summary(1, title: 'Old'),
          summary(2, title: 'Unread', unread: 3),
        ]
        ..pages = [message(5, text: 'hi')];
    });

    test('unread chats can be listed first', () async {
      final c = ChatListController(g);
      await c.start();
      final normal = c.chats.map((x) => x.title).toList();
      c.setUnreadFirst(true);
      expect(c.chats.first.title, 'Unread');
      c.setUnreadFirst(false);
      expect(c.chats.map((x) => x.title).toList(), normal);
      c.dispose();
    });

    test(
      'mark all as read reads every chat that has unread messages',
      () async {
        final c = ChatListController(g);
        await c.start();
        expect(await c.markAllRead(), 0);
        expect(g.read, [5]);
        c.dispose();
      },
    );
  });

  group('conversation', () {
    late FakeChatGateway g;

    setUp(() {
      g = FakeChatGateway()
        ..chats = [summary(1, title: 'Ann'), summary(2, title: 'Bob')]
        ..pages = [message(7, text: 'incoming')];
    });

    test('ghost mode does not send read receipts', () async {
      final c = ConversationController(
        g,
        summary(1),
        sendReadReceipts: () => false,
      );
      await c.start();
      expect(g.read, isEmpty);
      c.dispose();
    });

    test('read receipts are sent normally', () async {
      final c = ConversationController(g, summary(1));
      await c.start();
      expect(g.read, contains(7));
      c.dispose();
    });

    test('links can be sent without a preview', () async {
      final c = ConversationController(
        g,
        summary(1),
        noLinkPreview: () => true,
      );
      await c.start();
      await c.sendText('https://example.org');
      expect(g.sentWithoutPreview, ['https://example.org']);
      c.dispose();
    });

    test(
      'deleted messages stay (marked) only when asked to keep them',
      () async {
        final keep = ConversationController(
          g,
          summary(1),
          keepDeleted: () => true,
        );
        await keep.start();
        final id = keep.messages.first.id;
        g.controller.add(MessagesDeleted(1, [id]));
        await Future<void>.delayed(Duration.zero);
        expect(keep.messages.any((m) => m.id == id), isTrue);
        expect(keep.deletedIds, {id});
        keep.dispose();

        final drop = ConversationController(g, summary(1));
        await drop.start();
        g.controller.add(MessagesDeleted(1, [id]));
        await Future<void>.delayed(Duration.zero);
        expect(drop.messages.any((m) => m.id == id), isFalse);
        drop.dispose();
      },
    );

    test('forward without author sends a copy', () async {
      final c = ConversationController(g, summary(1));
      await c.start();
      expect(await c.forward(c.messages.first, 2, asCopy: true), isTrue);
      expect(g.forwardedAsCopy, [2]);
      c.dispose();
    });
  });

  group('settings', () {
    test('ghost, preview, streamer and background choices persist', () async {
      final store = _Store();
      final a = SettingsController(store: store)
        ..setGhostNoRead(true)
        ..setGhostNoTyping(true)
        ..setNoLinkPreview(true)
        ..setStreamerMode(true)
        ..setUnreadFirst(true)
        ..setChatBackground(2);
      final b = SettingsController(store: store);
      await b.load();
      expect(b.ghostNoRead, isTrue);
      expect(b.ghostNoTyping, isTrue);
      expect(b.noLinkPreview, isTrue);
      expect(b.streamerMode, isTrue);
      expect(b.unreadFirst, isTrue);
      expect(b.chatBackground, 2);
      a.dispose();
      b.dispose();
    });

    test('phone numbers are masked for streaming', () {
      expect(maskPhone('+8801712345678'), '+880••••••••78');
      expect(maskPhone('1234'), '1234');
    });
  });
}
