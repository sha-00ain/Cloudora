import 'package:cloudora/domain/chat/chat_gateway.dart';
import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/chat/chat_list_controller.dart';
import 'package:cloudora/features/chat/conversation_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';

Future<void> pump() => Future<void>.delayed(Duration.zero);

void main() {
  group('ChatListController', () {
    test('sorts pinned first then by order, filters by search', () async {
      final g = FakeChatGateway()
        ..chats = [
          summary(1, title: 'Alpha', order: 5),
          summary(2, title: 'Beta', order: 9),
          summary(3, title: 'Gamma', order: 1, pinned: true),
        ];
      final c = ChatListController(g);
      await c.start();
      expect(c.status, ChatListStatus.ready);
      expect(c.chats.map((e) => e.id).toList(), [3, 2, 1]);
      c.setQuery('alp');
      expect(c.chats.map((e) => e.id).toList(), [1]);
      c.dispose();
    });

    test('counts unread of unmuted chats and reacts to updates', () async {
      final g = FakeChatGateway()
        ..chats = [summary(1, unread: 2), summary(2, unread: 5, muted: true)];
      final c = ChatListController(g);
      await c.start();
      expect(c.totalUnread, 2);
      g.controller.add(ChatChanged(summary(1, unread: 7)));
      await pump();
      expect(c.totalUnread, 7);
      c.dispose();
    });
  });

  group('ConversationController', () {
    test(
      'loads oldest first, marks incoming read, closes on dispose',
      () async {
        final g = FakeChatGateway()
          ..pages = [message(3, outgoing: true), message(2), message(1)];
        final c = ConversationController(g, summary(1));
        await c.start();
        expect(c.messages.map((m) => m.id).toList(), [1, 2, 3]);
        expect(g.read, [2, 1]);
        c.dispose();
        await pump();
        expect(g.closed, 1);
      },
    );

    test('shows an error state and can retry', () async {
      final g = FakeChatGateway()..failHistory = true;
      final c = ConversationController(g, summary(1));
      await c.start();
      expect(c.status, ConversationStatus.error);
      g
        ..failHistory = false
        ..pages = [message(1)];
      await c.retry();
      expect(c.status, ConversationStatus.ready);
      expect(c.messages, hasLength(1));
      c.dispose();
    });

    test('loadOlder prepends without duplicates', () async {
      final g = FakeChatGateway()
        ..pages = [for (var i = 6; i >= 1; i--) message(i)];
      final c = ConversationController(g, summary(1), pageSize: 3);
      await c.start();
      expect(c.messages.map((m) => m.id).toList(), [4, 5, 6]);
      await c.loadOlder();
      expect(c.messages.map((m) => m.id).toList(), [1, 2, 3, 4, 5, 6]);
      c.dispose();
    });

    test('sends text, ignores blanks, and does not send to channels', () async {
      final g = FakeChatGateway();
      final c = ConversationController(g, summary(1));
      await c.start();
      await c.sendText('  ');
      expect(g.sent, isEmpty);
      await c.sendText(' hi ');
      expect(g.sent, ['hi']);
      expect(c.messages.last.outgoing, isTrue);
      c.dispose();

      final ro = ConversationController(g, summary(2, canSend: false));
      await ro.start();
      await ro.sendText('x');
      expect(g.sent, ['hi']);
      ro.dispose();
    });

    test('reports a send failure', () async {
      final g = FakeChatGateway()..failSend = true;
      final c = ConversationController(g, summary(1));
      await c.start();
      await c.sendText('hi');
      expect(c.takeNotice(), ConversationNotice.sendFailed);
      expect(c.takeNotice(), isNull);
      c.dispose();
    });

    test('deletes only own messages', () async {
      final g = FakeChatGateway()
        ..pages = [message(2, outgoing: true), message(1)];
      final c = ConversationController(g, summary(1));
      await c.start();
      await c.deleteOwn(c.byId(1)!);
      expect(g.deleted, isEmpty);
      await c.deleteOwn(c.byId(2)!);
      expect(g.deleted, [2]);
      expect(c.byId(2), isNull);
      c.dispose();
    });

    test('edits only own text messages and reports a failure', () async {
      final g = FakeChatGateway()
        ..pages = [message(2, outgoing: true, text: 'old'), message(1)];
      final c = ConversationController(g, summary(1));
      await c.start();
      await c.editText(c.byId(1)!, 'x'); // not mine
      expect(g.edited, isEmpty);
      await c.editText(c.byId(2)!, '  new  ');
      expect(g.edited, ['new']);
      expect(c.byId(2)!.text, 'new');
      g.failEdit = true;
      await c.editText(c.byId(2)!, 'again');
      expect(c.takeNotice(), ConversationNotice.editFailed);
      expect(c.byId(2)!.text, 'new');
      c.dispose();
    });

    test('applies live events', () async {
      final g = FakeChatGateway()..pages = [message(1)];
      final c = ConversationController(g, summary(1));
      await c.start();
      g.controller.add(MessageAdded(message(2)));
      await pump();
      expect(c.messages.map((m) => m.id).toList(), [1, 2]);
      g.controller.add(MessageAdded(message(2))); // duplicate
      g.controller.add(MessageAdded(message(9, chatId: 77))); // other chat
      await pump();
      expect(c.messages, hasLength(2));
      g.controller.add(MessageSettled(2, message(20)));
      await pump();
      expect(c.messages.map((m) => m.id).toList(), [1, 20]);
      g.controller.add(MessagesDeleted(1, [1]));
      await pump();
      expect(c.messages.map((m) => m.id).toList(), [20]);
      c.dispose();
    });
  });

  group('Phase 24 - chat list', () {
    test(
      'archive removes the chat at once; unarchive brings it back',
      () async {
        final g = FakeChatGateway()
          ..chats = [summary(1, title: 'A'), summary(2, title: 'B')];
        final c = ChatListController(g);
        await c.start();
        expect(await c.archive(c.chats.first), isTrue);
        expect(g.archiveCalls, hasLength(1));
        expect(c.chats, hasLength(1));
        final gone = summary(1, title: 'A');
        g.archived = [gone];
        final shown = await c.loadArchived();
        expect(shown!.single.id, 1);
        expect(await c.unarchive(gone), isTrue);
        await pump();
        expect(g.archiveCalls.last, (1, false));
        expect(c.chats.map((e) => e.id), contains(1));
        c.dispose();
      },
    );

    test('a refused action reports false and changes nothing', () async {
      final g = FakeChatGateway()..chats = [summary(1)];
      final c = ChatListController(g);
      await c.start();
      g.failAction = true;
      expect(await c.archive(c.chats.single), isFalse);
      expect(c.chats, hasLength(1));
      expect(await c.markUnread(c.chats.single, true), isFalse);
      expect(await c.clearHistory(c.chats.single), isFalse);
      c.dispose();
    });

    test('mark unread and clear history reach the gateway', () async {
      final g = FakeChatGateway()..chats = [summary(1)];
      final c = ChatListController(g);
      await c.start();
      expect(await c.markUnread(c.chats.single, true), isTrue);
      expect(await c.clearHistory(c.chats.single, forEveryone: true), isTrue);
      expect(g.unreadCalls, [(1, true)]);
      expect(g.clearCalls, [(1, true)]);
      c.dispose();
    });
  });

  group('Phase 24 - conversation', () {
    late FakeChatGateway g;
    late ConversationController c;
    setUp(() async {
      g = FakeChatGateway()
        ..pages = [message(2, text: 'two'), message(1, text: 'one')];
      c = ConversationController(g, summary(1));
      await c.start();
    });
    tearDown(() => c.dispose());

    test('a reaction shows at once and a second tap removes it', () async {
      final m = c.messages.last;
      await c.toggleReaction(m, '👍');
      expect(g.reactionCalls.last, (1, 2, '👍', true));
      expect(c.messages.last.reactions.single.mine, isTrue);
      await c.toggleReaction(c.messages.last, '👍');
      expect(g.reactionCalls.last.$4, isFalse);
      expect(c.messages.last.reactions, isEmpty);
    });

    test('choosing another emoji replaces mine', () async {
      await c.toggleReaction(c.messages.last, '👍');
      await c.toggleReaction(c.messages.last, '❤️');
      final r = c.messages.last.reactions;
      expect(r.single.emoji, '❤️');
      expect(r.single.mine, isTrue);
    });

    test('a refused reaction is rolled back and reported', () async {
      g.failAction = true;
      await c.toggleReaction(c.messages.last, '👍');
      expect(c.messages.last.reactions, isEmpty);
      expect(c.takeNotice(), ConversationNotice.actionFailed);
    });

    test('pin, forward, auto-delete, clear history', () async {
      final m = c.messages.last;
      expect(await c.setPinned(m, true), isTrue);
      expect(c.messages.last.pinned, isTrue);
      expect(await c.forward(m, 9), isTrue);
      expect(g.forwarded.single.$3, 9);
      expect(await c.setAutoDelete(const Duration(days: 7)), isTrue);
      expect(g.autoDeleteCalls.single.$2, const Duration(days: 7));
      expect(await c.clearHistory(), isTrue);
      expect(c.messages, isEmpty);
      g.failAction = true;
      expect(await c.setPinned(m, false), isFalse);
      expect(await c.forward(m, 9), isFalse);
    });

    test('drafts are saved only when changed and never throw', () async {
      await c.saveDraft('');
      expect(g.drafts, isEmpty, reason: 'same as the chat draft');
      await c.saveDraft('half');
      expect(g.drafts[1], 'half');
      g.failAction = true;
      await c.saveDraft('more'); // must not throw
    });

    test('a changed message from Telegram updates the reactions', () async {
      g.controller.add(
        MessageChanged(
          message(2, text: 'two').withReactions(const [
            MessageReaction(emoji: '🙏', count: 2, mine: false),
          ]),
        ),
      );
      await pump();
      expect(c.messages.last.reactions.single.count, 2);
    });
  });
}
