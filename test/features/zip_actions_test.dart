import 'dart:io';

import 'package:archive/archive.dart';
import 'package:cloudora/data/io/zip_tool.dart';
import 'package:cloudora/features/files/files_controller.dart';
import 'package:cloudora/features/files/zip_actions.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/files_fixture.dart';
import '../support/transfer_fakes.dart';

void main() {
  late FilesFixture fx;
  late FilesController c;
  late Directory dir;
  late ZipActions zip;

  setUp(() async {
    fx = FilesFixture();
    c = FilesController(services: fx.services, picker: fx.picker);
    dir = Directory.systemTemp.createTempSync('zip_actions');
    Directory('${dir.path}/out').createSync();
    zip = ZipActions(
      c,
      workDir: Directory('${dir.path}/work'),
      downloadDirectory: () async => '${dir.path}/out',
    );
    await fx.h.addFile('pack.zip', message: 5);
    await c.start();
    await eventually(() => c.status == FilesStatus.ready && !c.refreshing);
    c.takeNotice();
  });
  tearDown(() async {
    c.dispose();
    await fx.dispose();
    dir.deleteSync(recursive: true);
  });

  File makeZip(Map<String, List<int>> entries) {
    final a = Archive();
    entries.forEach((n, b) => a.addFile(ArchiveFile(n, b.length, b)));
    return File('${dir.path}/pack.zip')
      ..writeAsBytesSync(ZipEncoder().encode(a)!);
  }

  Future<ZipExtractResult> run(File downloaded) async {
    final before = fx.backend.downloads.length;
    final fut = zip.extract(c.files.single);
    await fx.backend.waitForDownloads(before + 1);
    fx.backend.downloads.last.succeed(downloaded.path);
    return fut;
  }

  test('isZipName', () {
    expect(ZipActions.isZipName('A.ZIP'), isTrue);
    expect(ZipActions.isZipName('a.rar'), isFalse);
  });

  test(
    'extract puts files into a folder named after the zip; a second run gets a new folder',
    () async {
      final r = await run(
        makeZip({
          'a.txt': [1],
          'd/b.txt': [2],
        }),
      );
      expect(r, isA<ZipExtracted>());
      expect((r as ZipExtracted).path, '${dir.path}/out/pack');
      expect(r.count, 2);
      expect(File('${dir.path}/out/pack/d/b.txt').readAsBytesSync(), [2]);
      expect(fx.backend.released, hasLength(1));
      final again = await run(
        makeZip({
          'a.txt': [1],
        }),
      );
      expect((again as ZipExtracted).path, '${dir.path}/out/pack (1)');
    },
  );

  test(
    'an unsafe zip extracts nothing and still releases the download',
    () async {
      final r = await run(
        makeZip({
          '../x.txt': [1],
        }),
      );
      expect((r as ZipExtractFailed).failure, ZipFailure.unsafe);
      expect(Directory('${dir.path}/out').listSync(), isEmpty);
      expect(fx.backend.released, hasLength(1));
    },
  );

  test('a failed download is reported without a failure kind', () async {
    final fut = zip.extract(c.files.single);
    await fx.backend.waitForDownloads(1);
    fx.backend.downloads.single.fail(StateError('net'));
    expect((await fut as ZipExtractFailed).failure, isNull);
  });

  test('compressAndUpload packs the files and skips missing ones', () async {
    final a = File('${dir.path}/one.txt')..writeAsStringSync('hello');
    final n = await zip.compressAndUpload([
      '${dir.path}/none',
      a.path,
    ], 'x.zip');
    expect(n, 1);
    final made = Directory(
      '${dir.path}/work',
    ).listSync(recursive: true).whereType<File>().single;
    expect(made.path, endsWith('x.zip'));
    final out = Directory('${dir.path}/unz');
    await const ZipTool().extract(made, out);
    expect(File('${out.path}/one.txt').readAsStringSync(), 'hello');
    expect(await zip.compressAndUpload(['${dir.path}/none'], 'y.zip'), 0);
    await ZipActions.cleanUpTemp(Directory('${dir.path}/work'));
    expect(Directory('${dir.path}/work').listSync(), isEmpty);
  });
}
