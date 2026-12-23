import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/domain/chat/jalali.dart';
import 'package:cloudora/domain/security/proxy_link.dart';
import 'package:cloudora/domain/security/security_gateway.dart';
import 'package:cloudora/features/chat/chat_list_controller.dart';
import 'package:cloudora/features/chat/conversation_controller.dart';
import 'package:cloudora/features/settings/settings_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';

void main() {
  localPinTests();
  test('Gregorian dates convert to the Persian calendar', () {
    expect(JalaliDate.fromGregorian(2024, 3, 20).toString(), '1403-01-01');
    expect(JalaliDate.fromGregorian(2026, 12, 11).toString(), '1405-09-20');
  });

  test('date style follows the setting', () {
    final c = SettingsController()..setPersianCalendar(true);
    expect(DateStyle.date(DateTime(2024, 3, 20)), '1403-01-01');
    c.setPersianCalendar(false);
    expect(DateStyle.date(DateTime(2024, 3, 20)), '2024-03-20');
    c.dispose();
  });

  test('text replacer rules are applied in order and bad rules dropped', () {
    final c = SettingsController()
      ..setReplacements(['brb=>be right back', 'nonsense', '=>x']);
    expect(c.replacements, ['brb=>be right back']);
    expect(c.applyReplacements('ok brb'), 'ok be right back');
    c.dispose();
  });

  test('proxy links are read, other links are refused', () {
    final mt = parseProxyLink(
      'https://t.me/proxy?server=1.2.3.4&port=443&secret=abcd',
    );
    expect(mt?.kind, ProxyKind.mtproto);
    expect(mt?.port, 443);
    expect(mt?.secret, 'abcd');
    final s5 = parseProxyLink(
      'tg://socks?server=h.example&port=1080&user=u&pass=p',
    );
    expect(s5?.kind, ProxyKind.socks5);
    expect(s5?.username, 'u');
    expect(parseProxyLink('vmess://abc'), isNull);
    expect(parseProxyLink('ss://abc'), isNull);
    expect(parseProxyLink('tg://proxy?server=x&port=0&secret=a'), isNull);
    expect(parseProxyLink('tg://proxy?server=x&port=443'), isNull);
  });

  group('forum topics', () {
    test('a topic view loads that topic and replies into it', () async {
      final g = FakeChatGateway()
        ..chats = [summary(1, title: 'Forum')]
        ..pages = [message(5, text: 'in topic')];
      final c = ConversationController(g, summary(1), topicId: 77);
      await c.start();
      expect(g.historyTopics, contains(77));
      await c.sendText('hello');
      expect(g.sentReplyTo.last, 77);
      c.dispose();
    });

    test('a normal chat does not reply into a topic', () async {
      final g = FakeChatGateway()..chats = [summary(1)];
      final c = ConversationController(g, summary(1));
      await c.start();
      await c.sendText('hello');
      expect(g.sentReplyTo.last, isNull);
      c.dispose();
    });
  });

  test('the fake gateway serves topics and stories', () async {
    final g = FakeChatGateway()
      ..topics = [const ForumTopic(id: 3, title: 'General', general: true)]
      ..storyChats = [
        const StoryChat(chatId: 9, title: 'Ann', hasUnseen: true),
      ];
    expect((await g.forumTopics(1)).single.title, 'General');
    expect((await g.activeStories()).single.hasUnseen, isTrue);
  });
}

void localPinTests() {
  group('local pins', () {
    test('a pin Telegram refuses is kept on this device', () async {
      final g = FakeChatGateway()
        ..chats = [summary(1, title: 'A'), summary(2, title: 'B')]
        ..failAction = true;
      final c = ChatListController(g);
      await c.start();
      Set<int>? saved;
      c.onLocalPinsChanged = (s) => saved = s;
      final b = c.chats.firstWhere((x) => x.id == 2);
      expect(await c.setPinned(b, true), isTrue);
      expect(saved, {2});
      expect(c.chats.first.id, 2);
      expect(await c.setPinned(b, false), isTrue);
      expect(saved, isEmpty);
      c.dispose();
    });
  });
}
