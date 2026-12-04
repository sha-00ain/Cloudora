import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Why a vault file could not be read.
enum VaultFailure {
  /// Not a Cloudora vault file (wrong header).
  notVault,

  /// Made by a newer version of the app.
  unsupportedVersion,

  /// Wrong password, or the file was changed or damaged. These cannot be told
  /// apart: the cipher only says that the check failed.
  wrongPasswordOrDamaged,

  /// The file ends early.
  truncated,
}

class VaultException implements Exception {
  const VaultException(this.failure);
  final VaultFailure failure;

  @override
  String toString() => 'VaultException($failure)';
}

/// Client-side encryption of whole files, done on this device before upload.
///
/// Format (version 1), everything after the header is AES-256-GCM:
/// ```
/// "CLDVAULT" | version(1) | iterations(u32) | salt(16) | noncePrefix(7) | chunkSize(u32)
/// chunk 0 | chunk 1 | ...        each chunk = ciphertext + 16-byte tag
/// ```
/// * The key comes from the password with PBKDF2-HMAC-SHA256 and a random
///   salt per file, so a vault file can be opened anywhere with only its
///   password. Nothing about the vault is stored on the device.
/// * Every chunk has its own nonce (prefix, counter, last-chunk flag) and the
///   header is authenticated, so reordering, cutting off the end or changing
///   the header is detected.
/// * File names are NOT hidden: only the content is encrypted.
/// * There is no recovery. A forgotten password means the content is gone.
class VaultCipher {
  VaultCipher({
    this.iterations = 150000,
    this.chunkSize = 1 << 20,
    Random? random,
  }) : _random = random ?? Random.secure();

  final int iterations;
  final int chunkSize;
  final Random _random;

  static const extension = '.cvault';
  static const _magic = [0x43, 0x4c, 0x44, 0x56, 0x41, 0x55, 0x4c, 0x54];
  static const _version = 1;
  static const _headerLength = 8 + 1 + 4 + 16 + 7 + 4;
  static const _tag = 16;
  static const _maxIterations = 5000000;
  static const _maxChunk = 16 << 20;

  static final _gcm = AesGcm.with256bits();

  static bool isVaultName(String name) =>
      name.toLowerCase().endsWith(extension);

  static String vaultName(String name) => '$name$extension';

  /// `report.pdf.cvault` -> `report.pdf`.
  static String originalName(String name) => isVaultName(name)
      ? name.substring(0, name.length - extension.length)
      : name;

  Uint8List _bytes(int n) =>
      Uint8List.fromList(List.generate(n, (_) => _random.nextInt(256)));

  Future<SecretKey> _key(String password, List<int> salt, int rounds) {
    final kdf = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: rounds,
      bits: 256,
    );
    return kdf.deriveKeyFromPassword(password: password, nonce: salt);
  }

  static List<int> _nonce(List<int> prefix, int counter, bool last) {
    final n = Uint8List(12)..setRange(0, 7, prefix);
    ByteData.sublistView(n).setUint32(7, counter);
    n[11] = last ? 1 : 0;
    return n;
  }

  /// Encrypts [src] into [dst] (created or overwritten).
  Future<void> encryptFile(File src, File dst, String password) async {
    final salt = _bytes(16);
    final prefix = _bytes(7);
    final header = Uint8List(_headerLength);
    final view = ByteData.sublistView(header);
    header.setRange(0, 8, _magic);
    header[8] = _version;
    view.setUint32(9, iterations);
    header.setRange(13, 29, salt);
    header.setRange(29, 36, prefix);
    view.setUint32(36, chunkSize);
    final key = await _key(password, salt, iterations);

    final input = await src.open();
    final output = await dst.open(mode: FileMode.write);
    try {
      final length = await input.length();
      final chunks = length == 0 ? 1 : (length + chunkSize - 1) ~/ chunkSize;
      await output.writeFrom(header);
      for (var i = 0; i < chunks; i++) {
        final want = min(chunkSize, length - i * chunkSize);
        final clear = want <= 0 ? Uint8List(0) : await input.read(want);
        if (clear.length != want && want > 0) {
          throw const VaultException(VaultFailure.truncated);
        }
        final box = await _gcm.encrypt(
          clear,
          secretKey: key,
          nonce: _nonce(prefix, i, i == chunks - 1),
          aad: header,
        );
        await output.writeFrom(box.cipherText);
        await output.writeFrom(box.mac.bytes);
      }
    } on Object {
      await output.close();
      await input.close();
      if (await dst.exists()) await dst.delete();
      rethrow;
    }
    await output.close();
    await input.close();
  }

  /// Decrypts [src] into [dst]. On any failure [dst] is removed, so a
  /// half-written plaintext file is never left behind.
  Future<void> decryptFile(File src, File dst, String password) async {
    final input = await src.open();
    RandomAccessFile? output;
    try {
      final total = await input.length();
      if (total < _headerLength) {
        throw VaultException(
          total >= 8 ? VaultFailure.truncated : VaultFailure.notVault,
        );
      }
      final header = await input.read(_headerLength);
      for (var i = 0; i < 8; i++) {
        if (header[i] != _magic[i]) {
          throw const VaultException(VaultFailure.notVault);
        }
      }
      if (header[8] != _version) {
        throw const VaultException(VaultFailure.unsupportedVersion);
      }
      final view = ByteData.sublistView(header);
      final rounds = view.getUint32(9);
      final size = view.getUint32(36);
      if (rounds < 1 ||
          rounds > _maxIterations ||
          size < 1 ||
          size > _maxChunk) {
        throw const VaultException(VaultFailure.notVault);
      }
      final salt = header.sublist(13, 29);
      final prefix = header.sublist(29, 36);
      final key = await _key(password, salt, rounds);

      output = await dst.open(mode: FileMode.write);
      var remaining = total - _headerLength;
      var i = 0;
      while (true) {
        final last = remaining <= size + _tag;
        final take = last ? remaining : size + _tag;
        if (take < _tag) throw const VaultException(VaultFailure.truncated);
        final block = await input.read(take);
        if (block.length != take) {
          throw const VaultException(VaultFailure.truncated);
        }
        final box = SecretBox(
          block.sublist(0, take - _tag),
          nonce: _nonce(prefix, i, last),
          mac: Mac(block.sublist(take - _tag)),
        );
        final List<int> clear;
        try {
          clear = await _gcm.decrypt(box, secretKey: key, aad: header);
        } on SecretBoxAuthenticationError {
          throw const VaultException(VaultFailure.wrongPasswordOrDamaged);
        }
        await output.writeFrom(clear);
        remaining -= take;
        i++;
        if (last) break;
      }
      await output.close();
      output = null;
      await input.close();
    } on Object {
      await output?.close();
      await input.close();
      if (await dst.exists()) await dst.delete();
      rethrow;
    }
  }
}
