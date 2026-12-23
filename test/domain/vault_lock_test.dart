import 'package:cloudora/domain/security/vault_lock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('VaultLock', () {
    test('hash matches only the same secret and salt', () {
      final salt = VaultLock.newSalt();
      final hash = VaultLock.hash('1234', salt, iterations: 10);
      expect(VaultLock.matches('1234', salt, hash, iterations: 10), isTrue);
      expect(VaultLock.matches('1235', salt, hash, iterations: 10), isFalse);
      expect(
        VaultLock.matches('1234', VaultLock.newSalt(), hash, iterations: 10),
        isFalse,
      );
    });

    test('validates PINs', () {
      expect(VaultLock.validPin('1234'), isTrue);
      expect(VaultLock.validPin('123'), isFalse);
      expect(VaultLock.validPin('123456789'), isFalse);
      expect(VaultLock.validPin('12a4'), isFalse);
    });

    test('validates patterns', () {
      expect(VaultLock.validPattern([0, 1, 2, 5]), isTrue);
      expect(VaultLock.validPattern([0, 1, 2]), isFalse);
      expect(VaultLock.validPattern([0, 1, 1, 2]), isFalse);
      expect(VaultLock.validPattern([0, 1, 2, 9]), isFalse);
      expect(VaultLock.patternSecret([0, 1, 2, 5]), '0-1-2-5');
    });
  });
}
