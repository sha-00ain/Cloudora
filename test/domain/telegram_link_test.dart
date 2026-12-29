import 'package:cloudora/domain/chat/telegram_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('invite links of every shape are read', () {
    for (final u in [
      'https://t.me/+AbCdEfGh12',
      'https://t.me/joinchat/AbCdEfGh12',
      'tg://join?invite=AbCdEfGh12',
      'http://telegram.me/+AbCdEfGh12',
    ]) {
      final l = parseTelegramLink(Uri.parse(u));
      expect(l, isA<InviteLink>(), reason: u);
      expect((l! as InviteLink).hash, 'AbCdEfGh12');
    }
  });

  test('public chat links keep the username and message number', () {
    final l = parseTelegramLink(Uri.parse('https://t.me/some_channel/42'));
    expect(l, isA<PublicLink>());
    final p = l! as PublicLink;
    expect(p.username, 'some_channel');
    expect(p.messageId, 42);
    expect(
      parseTelegramLink(Uri.parse('tg://resolve?domain=durov')),
      isA<PublicLink>(),
    );
  });

  test('tools and ordinary web addresses are not chat links', () {
    expect(
      parseTelegramLink(Uri.parse('https://t.me/proxy?server=a&port=1')),
      isNull,
    );
    expect(
      parseTelegramLink(Uri.parse('https://t.me/addstickers/Pack')),
      isNull,
    );
    expect(
      parseTelegramLink(Uri.parse('https://example.com/some_channel')),
      isNull,
    );
    expect(parseTelegramLink(Uri.parse('https://t.me/ab')), isNull);
    expect(parseTelegramLink(Uri.parse('mailto:a@b.c')), isNull);
  });
}
