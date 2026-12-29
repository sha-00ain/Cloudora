import 'dart:math';

import 'package:cloudora/domain/security/passcode_service.dart';
import 'package:cloudora/features/chat/chat_list_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';
import '../../support/security_fakes.dart';

void main() {
  late PasscodeService lock;
  late FakeChatGateway g;
  late ChatListController c;

  setUp(() async {
    lock = PasscodeService(
      MemPasscodeStore(),
      random: Random(1),
      iterations: 5,
    );
    await lock.setPasscode('4321');
    g = FakeChatGateway()
      ..chats = [
        summary(1, title: 'Alpha', order: 3, unread: 2),
        summary(2, title: 'Secret', order: 2, unread: 5),
        summary(3, title: 'Gamma', order: 1),
      ];
    c = ChatListController(g, passcode: lock);
    await c.start();
  });
  tearDown(() => c.dispose());

  test('a hidden chat leaves the list, search and unread badge', () async {
    expect(c.chats.map((e) => e.id), [1, 2, 3]);
    await lock.hideChat(2);
    expect(c.chats.map((e) => e.id), [1, 3]);
    c.setQuery('secret');
    expect(c.chats, isEmpty);
    c.setQuery('');
    expect(c.totalUnread, 2);
  });

  test('revealing brings it back, locking hides it again', () async {
    await lock.hideChat(2);
    expect(await lock.revealHidden('4321'), isTrue);
    expect(c.chats.map((e) => e.id), [1, 2, 3]);
    lock.lock();
    expect(c.chats.map((e) => e.id), [1, 3]);
  });

  test('a hidden chat cannot stay selected', () async {
    c.select(2);
    expect(c.selected, isNotNull);
    await lock.hideChat(2);
    expect(c.selected, isNull);
  });

  test('the decoy passcode never shows hidden chats', () async {
    await lock.setDecoy('1111');
    await lock.hideChat(2);
    lock.lock();
    await lock.unlock('1111');
    expect(c.chats.map((e) => e.id), [1, 3]);
  });

  test('without a passcode service nothing is hidden', () async {
    final plain = ChatListController(g);
    await plain.start();
    expect(plain.chats, hasLength(3));
    plain.dispose();
  });
}
