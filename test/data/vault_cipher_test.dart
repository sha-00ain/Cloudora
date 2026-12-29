import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloudora/data/io/vault_cipher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  // Few KDF rounds and tiny chunks keep the tests fast and multi-chunk.
  final cipher = VaultCipher(
    iterations: 1000,
    chunkSize: 1024,
    random: Random(7),
  );

  setUp(() => dir = Directory.systemTemp.createTempSync('vault_test'));
  tearDown(() => dir.deleteSync(recursive: true));

  File file(String name, [List<int>? bytes]) {
    final f = File('${dir.path}/$name');
    if (bytes != null) f.writeAsBytesSync(bytes);
    return f;
  }

  Uint8List data(int n) =>
      Uint8List.fromList(List.generate(n, (i) => (i * 31 + 7) & 255));

  Future<File> seal(List<int> bytes, [String pw = 'correct horse']) async {
    final src = file('src.bin', bytes);
    final enc = file('enc.cvault');
    await cipher.encryptFile(src, enc, pw);
    return enc;
  }

  for (final n in [0, 1, 1023, 1024, 1025, 2048, 5000]) {
    test('round trip of $n bytes', () async {
      final bytes = data(n);
      final enc = await seal(bytes);
      expect(
        enc.lengthSync(),
        greaterThan(n),
        reason: 'header and tags add bytes',
      );
      final out = file('out.bin');
      await cipher.decryptFile(enc, out, 'correct horse');
      expect(out.readAsBytesSync(), bytes);
    });
  }

  test('the ciphertext does not contain the plaintext', () async {
    final bytes = Uint8List.fromList(List.filled(2000, 65));
    final enc = (await seal(bytes)).readAsBytesSync();
    expect(enc.where((b) => b == 65).length, lessThan(100));
  });

  test('the same file encrypts differently each time', () async {
    final src = file('s', data(100));
    final a = file('a.cvault');
    final b = file('b.cvault');
    await cipher.encryptFile(src, a, 'pw');
    await cipher.encryptFile(src, b, 'pw');
    expect(a.readAsBytesSync(), isNot(b.readAsBytesSync()));
  });

  Future<VaultFailure?> failureOf(
    File enc, {
    String pw = 'correct horse',
  }) async {
    final out = file('out.bin');
    try {
      await cipher.decryptFile(enc, out, pw);
    } on VaultException catch (e) {
      expect(
        out.existsSync(),
        isFalse,
        reason: 'no plaintext may be left behind',
      );
      return e.failure;
    }
    return null;
  }

  test('a wrong password fails and leaves no output', () async {
    final enc = await seal(data(3000));
    expect(
      await failureOf(enc, pw: 'nope'),
      VaultFailure.wrongPasswordOrDamaged,
    );
  });

  test('a changed byte in any chunk is detected', () async {
    final enc = await seal(data(3000));
    final bytes = enc.readAsBytesSync();
    bytes[bytes.length - 5] ^= 1;
    enc.writeAsBytesSync(bytes);
    expect(await failureOf(enc), VaultFailure.wrongPasswordOrDamaged);
  });

  test('a changed header is detected', () async {
    final enc = await seal(data(100));
    final bytes = enc.readAsBytesSync();
    bytes[30] ^= 1; // nonce prefix
    enc.writeAsBytesSync(bytes);
    expect(await failureOf(enc), VaultFailure.wrongPasswordOrDamaged);
  });

  test('cutting off the last chunk is detected', () async {
    final enc = await seal(data(3000));
    final bytes = enc.readAsBytesSync();
    // Drop the final (partial) chunk; the new "last" chunk was not marked last.
    enc.writeAsBytesSync(bytes.sublist(0, 40 + 2 * (1024 + 16)));
    expect(await failureOf(enc), VaultFailure.wrongPasswordOrDamaged);
  });

  test('swapping two chunks is detected', () async {
    final enc = await seal(data(3000));
    final bytes = enc.readAsBytesSync();
    const c = 1024 + 16;
    final first = bytes.sublist(40, 40 + c);
    final second = bytes.sublist(40 + c, 40 + 2 * c);
    bytes.setRange(40, 40 + c, second);
    bytes.setRange(40 + c, 40 + 2 * c, first);
    enc.writeAsBytesSync(bytes);
    expect(await failureOf(enc), VaultFailure.wrongPasswordOrDamaged);
  });

  test('files that are not vault files are refused', () async {
    expect(await failureOf(file('x', data(500))), VaultFailure.notVault);
    expect(await failureOf(file('tiny', [1, 2, 3])), VaultFailure.notVault);
    final truncatedHeader = file('t', [...'CLDVAULT'.codeUnits, 1, 0, 0]);
    expect(await failureOf(truncatedHeader), VaultFailure.truncated);
  });

  test('a newer format version is refused', () async {
    final enc = await seal(data(10));
    final bytes = enc.readAsBytesSync()..[8] = 9;
    enc.writeAsBytesSync(bytes);
    expect(await failureOf(enc), VaultFailure.unsupportedVersion);
  });

  test('a different chunk size and rounds are read from the header', () async {
    final other = VaultCipher(
      iterations: 2000,
      chunkSize: 700,
      random: Random(1),
    );
    final src = file('s', data(2500));
    final enc = file('e.cvault');
    await other.encryptFile(src, enc, 'pw');
    final out = file('o');
    await cipher.decryptFile(enc, out, 'pw'); // `cipher` has other settings
    expect(out.readAsBytesSync(), data(2500));
  });

  test('name helpers', () {
    expect(VaultCipher.vaultName('a.pdf'), 'a.pdf.cvault');
    expect(VaultCipher.isVaultName('A.PDF.CVAULT'), isTrue);
    expect(VaultCipher.isVaultName('a.pdf'), isFalse);
    expect(VaultCipher.originalName('a.pdf.cvault'), 'a.pdf');
    expect(VaultCipher.originalName('a.pdf'), 'a.pdf');
  });
}
