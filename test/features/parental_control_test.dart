import 'package:cloudora/domain/security/vault_lock.dart';
import 'package:cloudora/features/privacy/safety_pages.dart';
import 'package:cloudora/features/settings/settings_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('off by default; enabling needs a PIN that checks out', () {
    final s = SettingsController();
    final p = ParentalControl(s);
    expect(p.on, isFalse);
    expect(p.restriction, isNull);
    p.enable('1234');
    expect(p.on, isTrue);
    expect(p.lock.kind, VaultLockKind.pin);
    expect(p.lock.verify('1234'), isTrue);
    expect(p.lock.verify('0000'), isFalse);
  });

  test('allowed chats restrict the list and survive parsing', () {
    final p = ParentalControl(SettingsController())..enable('4321');
    p.setAllowed({5, 9});
    expect(p.restriction, {5, 9});
    expect(ParentalControl.parseIds('5, 9,x,'), {5, 9});
  });

  test('disabling clears the PIN and the restriction', () {
    final p = ParentalControl(SettingsController())..enable('4321');
    p.setAllowed({1});
    p.disable();
    expect(p.on, isFalse);
    expect(p.restriction, isNull);
    expect(p.lock.kind, VaultLockKind.none);
  });
}
