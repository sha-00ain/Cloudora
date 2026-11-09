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
}
