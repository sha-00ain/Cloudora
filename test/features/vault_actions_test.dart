import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloudora/data/io/vault_cipher.dart';
import 'package:cloudora/features/files/files_controller.dart';
import 'package:cloudora/features/files/vault_actions.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/files_fixture.dart';
import '../support/index_harness.dart';
import '../support/transfer_fakes.dart';

void main() {
  late FilesFixture fx;
  late FilesController c;
  late Directory dir;
  late VaultActions vault;
  final cipher = VaultCipher(
    iterations: 1000,
    chunkSize: 512,
    random: Random(3),
  );

  setUp(() {
    fx = FilesFixture();
    c = FilesController(services: fx.services, picker: fx.picker);
    dir = Directory.systemTemp.createTempSync('vault_actions');
    Directory('${dir.path}/out').createSync();
    vault = VaultActions(
      c,
      cipher: cipher,
      workDir: Directory('${dir.path}/work'),
      downloadDirectory: () async => '${dir.path}/out',
    );
  });
  tearDown(() async {
    c.dispose();
    await fx.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<void> startReady() async {
    await c.start();
    await eventually(() => c.status == FilesStatus.ready && !c.refreshing);
    c.takeNotice();
  }

  Future<VaultDecryptResult> decryptWith(
    String password,
    File vaultFile,
  ) async {
    await fx.h.addFile('secret.txt.cvault', message: 5);
    await startReady();
    final fut = vault.decrypt(c.files.single, password);
    await fx.backend.waitForDownloads(1);
    fx.backend.downloads.single.succeed(vaultFile.path);
    return fut;
  }

  Future<File> sealed(List<int> bytes) async {
    final src = File('${dir.path}/secret.txt')..writeAsBytesSync(bytes);
    final enc = File('${dir.path}/secret.txt.cvault');
    await cipher.encryptFile(src, enc, 'pw');
    return enc;
  }

  test('decrypt saves the original name into the download folder', () async {
    final bytes = Uint8List.fromList(List.generate(1300, (i) => i & 255));
    final r = await decryptWith('pw', await sealed(bytes));
    expect(r, isA<VaultDecrypted>());
    final path = (r as VaultDecrypted).path;
    expect(path, '${dir.path}/out/secret.txt');
    expect(File(path).readAsBytesSync(), bytes);
    expect(fx.backend.released, hasLength(1));
  });

  test('an existing file is not overwritten', () async {
    File('${dir.path}/out/secret.txt').writeAsStringSync('mine');
    final r = await decryptWith('pw', await sealed([1, 2, 3]));
    expect((r as VaultDecrypted).path, '${dir.path}/out/secret (1).txt');
    expect(File('${dir.path}/out/secret.txt').readAsStringSync(), 'mine');
  });

  test('a wrong password reports it, leaves nothing and releases', () async {
    final r = await decryptWith('bad', await sealed([1, 2, 3]));
    expect(
      (r as VaultDecryptFailed).failure,
      VaultFailure.wrongPasswordOrDamaged,
    );
    expect(Directory('${dir.path}/out').listSync(), isEmpty);
    expect(fx.backend.released, hasLength(1));
  });

  test('a failed download is reported without a failure kind', () async {
    await fx.h.addFile('secret.txt.cvault', message: 5);
    await startReady();
    final fut = vault.decrypt(c.files.single, 'pw');
    await fx.backend.waitForDownloads(1);
    fx.backend.downloads.single.fail(StateError('net'));
    expect((await fut as VaultDecryptFailed).failure, isNull);
  });

  test('encrypt skips missing files and leaves originals unchanged', () async {
    await startReady();
    final src = File('${dir.path}/doc.txt')..writeAsStringSync('hello');
    final n = await vault.encryptAndUpload([
      '${dir.path}/none',
      src.path,
    ], 'pw');
    expect(n, 1);
    expect(src.readAsStringSync(), 'hello');
    final made = Directory(
      '${dir.path}/work',
    ).listSync(recursive: true).whereType<File>().single;
    expect(made.path, endsWith('doc.txt.cvault'));
    final back = File('${dir.path}/back.txt');
    await cipher.decryptFile(made, back, 'pw');
    expect(back.readAsStringSync(), 'hello');
  });

  test('cleanUpTemp removes leftovers', () async {
    final w = Directory('${dir.path}/work')..createSync();
    File('${w.path}/x.cvault').writeAsStringSync('x');
    await VaultActions.cleanUpTemp(w);
    expect(w.listSync(), isEmpty);
  });
}
