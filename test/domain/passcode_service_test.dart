import 'dart:math';

import 'package:cloudora/domain/security/passcode_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/security_fakes.dart';

void main() {
  late MemPasscodeStore store;
  late DateTime now;
  late PasscodeService s;

  PasscodeService make() => PasscodeService(
    store,
    clock: () => now,
    random: Random(1),
    iterations: 5,
  );

  setUp(() {
    store = MemPasscodeStore();
    now = DateTime(2026, 11, 8, 12);
    s = make();
  });

  test('format check', () {
    expect(PasscodeService.isValidFormat('1234'), isTrue);
    expect(PasscodeService.isValidFormat('12345678'), isTrue);
    expect(PasscodeService.isValidFormat('123'), isFalse);
    expect(PasscodeService.isValidFormat('123456789'), isFalse);
    expect(PasscodeService.isValidFormat('12a4'), isFalse);
  });

  test('stores a salted hash, never the passcode', () async {
    await s.load();
    expect(s.isSet, isFalse);
    await s.setPasscode('4321');
    expect(s.isSet, isTrue);
    expect(s.locked, isFalse);
    final json = store.record!.toJson().toString();
    expect(json.contains('4321'), isFalse);
    await expectLater(s.setPasscode('12'), throwsArgumentError);
  });

  test('starts locked when a passcode exists, and unlocks with it', () async {
    await s.setPasscode('4321');
    final fresh = make();
    await fresh.load();
    expect(fresh.locked, isTrue);
    expect(await fresh.unlock('0000'), isFalse);
    expect(fresh.locked, isTrue);
    expect(await fresh.unlock('4321'), isTrue);
    expect(fresh.locked, isFalse);
  });

  test('five wrong tries make the next one wait', () async {
    await s.setPasscode('4321');
    for (var i = 0; i < 5; i++) {
      expect(await s.verify('0000'), isFalse);
    }
    expect(s.waitRemaining, isNotNull);
    // Even the right passcode is refused while waiting.
    expect(await s.verify('4321'), isFalse);
    now = now.add(const Duration(seconds: 31));
    expect(s.waitRemaining, isNull);
    expect(await s.verify('4321'), isTrue);
  });

  test('auto-lock honours the timeout', () async {
    await s.setPasscode('4321');
    await s.setAutoLock(AutoLock.fiveMinutes);

    s.onBackground();
    now = now.add(const Duration(minutes: 2));
    s.onForeground();
    expect(s.locked, isFalse);

    s.onBackground();
    now = now.add(const Duration(minutes: 6));
    s.onForeground();
    expect(s.locked, isTrue);
  });

  test('immediately locks on every return', () async {
    await s.setPasscode('4321');
    await s.setAutoLock(AutoLock.immediately);
    s.onBackground();
    s.onForeground();
    expect(s.locked, isTrue);
  });

  test('clear turns it off', () async {
    await s.setPasscode('4321');
    await s.clear();
    expect(s.isSet, isFalse);
    expect(store.record, isNull);
    expect(s.locked, isFalse);
  });

  group('Phase 22: panic lock, decoy, hidden chats', () {
    test('lock() locks at once and needs the passcode again', () async {
      await s.setPasscode('4321');
      expect(s.locked, isFalse);
      s.lock();
      expect(s.locked, isTrue);
      expect(await s.unlock('4321'), isTrue);
      expect(s.locked, isFalse);
    });

    test('lock() without a passcode does nothing', () {
      s.lock();
      expect(s.locked, isFalse);
    });

    test('the decoy passcode opens the app in decoy mode', () async {
      await s.setPasscode('4321');
      await s.setDecoy('1111');
      expect(s.hasDecoy, isTrue);
      expect(store.record!.toJson().toString().contains('1111'), isFalse);
      s.lock();
      expect(await s.unlock('1111'), isTrue);
      expect(s.inDecoyMode, isTrue);
      s.lock();
      expect(s.inDecoyMode, isFalse);
      expect(await s.unlock('4321'), isTrue);
      expect(s.inDecoyMode, isFalse);
    });

    test(
      'the decoy must differ from the passcode and survives a change',
      () async {
        await s.setPasscode('4321');
        await expectLater(s.setDecoy('4321'), throwsArgumentError);
        await expectLater(s.setDecoy('12'), throwsArgumentError);
        await s.setDecoy('1111');
        await s.setPasscode('2222');
        expect(s.hasDecoy, isTrue);
        await s.setPasscode('1111'); // equals the decoy -> decoy is dropped
        expect(s.hasDecoy, isFalse);
      },
    );

    test('the decoy can be removed, and is gone after a reload', () async {
      await s.setPasscode('4321');
      await s.setDecoy('1111');
      await s.clearDecoy();
      final fresh = make();
      await fresh.load();
      expect(fresh.hasDecoy, isFalse);
      expect(await fresh.unlock('1111'), isFalse);
    });

    test('a decoy needs a passcode first', () async {
      await expectLater(s.setDecoy('1111'), throwsStateError);
      await expectLater(s.hideChat(1), throwsStateError);
    });

    test(
      'hidden chats are concealed until the passcode reveals them',
      () async {
        await s.setPasscode('4321');
        await s.hideChat(7);
        expect(s.isConcealed(7), isTrue);
        expect(s.isConcealed(8), isFalse);
        expect(await s.revealHidden('0000'), isFalse);
        expect(s.isConcealed(7), isTrue);
        expect(await s.revealHidden('4321'), isTrue);
        expect(s.isConcealed(7), isFalse);
        s.concealHidden();
        expect(s.isConcealed(7), isTrue);
      },
    );

    test('locking conceals hidden chats again', () async {
      await s.setPasscode('4321');
      await s.hideChat(7);
      await s.revealHidden('4321');
      s.lock();
      await s.unlock('4321');
      expect(s.isConcealed(7), isTrue);
    });

    test('decoy mode can never reveal hidden chats', () async {
      await s.setPasscode('4321');
      await s.setDecoy('1111');
      await s.hideChat(7);
      s.lock();
      await s.unlock('1111');
      expect(await s.revealHidden('4321'), isFalse);
      expect(s.isConcealed(7), isTrue);
    });

    test('hidden chats are saved and can be unhidden', () async {
      await s.setPasscode('4321');
      await s.hideChat(7);
      await s.hideChat(7);
      await s.hideChat(9);
      final fresh = make();
      await fresh.load();
      expect(fresh.hiddenChatIds, {7, 9});
      await fresh.unhideChat(7);
      expect(fresh.hiddenChatIds, {9});
    });

    test('an old record without the new fields still loads', () {
      final r = PasscodeRecord.fromJson({
        'salt': 'a',
        'hash': 'b',
        'autoLock': 'oneMinute',
      });
      expect(r.hasDecoy, isFalse);
      expect(r.hiddenChats, isEmpty);
    });

    test(
      'turning the passcode off forgets hidden chats and the decoy',
      () async {
        await s.setPasscode('4321');
        await s.hideChat(7);
        await s.clear();
        expect(s.isConcealed(7), isFalse);
        expect(s.hiddenChatIds, isEmpty);
      },
    );
  });
}
