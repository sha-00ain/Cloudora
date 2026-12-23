import 'dart:io';

import 'package:archive/archive.dart';
import 'package:cloudora/data/io/zip_tool.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('zip_tool'));
  tearDown(() => dir.deleteSync(recursive: true));

  File zipOf(
    Map<String, List<int>> entries, {
    List<String> folders = const [],
  }) {
    final a = Archive();
    for (final f in folders) {
      a.addFile(ArchiveFile('$f/', 0, <int>[])..isFile = false);
    }
    entries.forEach((n, b) => a.addFile(ArchiveFile(n, b.length, b)));
    final f = File('${dir.path}/t.zip');
    f.writeAsBytesSync(ZipEncoder().encode(a)!);
    return f;
  }

  test('safeRelative accepts normal paths and refuses escapes', () {
    expect(ZipTool.safeRelative('a/b.txt'), 'a/b.txt');
    expect(ZipTool.safeRelative('./a//b.txt'), 'a/b.txt');
    expect(ZipTool.safeRelative('a\\b.txt'), 'a/b.txt');
    expect(ZipTool.safeRelative('../x'), isNull);
    expect(ZipTool.safeRelative('a/../../x'), isNull);
    expect(ZipTool.safeRelative('/etc/passwd'), isNull);
    expect(ZipTool.safeRelative('C:\\Windows\\x'), isNull);
    expect(ZipTool.safeRelative(''), isNull);
    expect(ZipTool.safeRelative('a/b:c'), isNull);
  });

  test('extract writes files and sub-folders', () async {
    final z = zipOf(
      {
        'a.txt': [1, 2, 3],
        'sub/dir/b.bin': [9],
      },
      folders: ['sub'],
    );
    final out = Directory('${dir.path}/out');
    final n = await const ZipTool().extract(z, out);
    expect(n, 2);
    expect(File('${out.path}/a.txt').readAsBytesSync(), [1, 2, 3]);
    expect(File('${out.path}/sub/dir/b.bin').readAsBytesSync(), [9]);
  });

  test(
    'a zip-slip entry fails the whole extraction and writes nothing',
    () async {
      final z = zipOf({
        'ok.txt': [1],
        '../evil.txt': [2],
      });
      final out = Directory('${dir.path}/out');
      await expectLater(
        const ZipTool().extract(z, out),
        throwsA(
          isA<ZipException>().having(
            (e) => e.failure,
            'failure',
            ZipFailure.unsafe,
          ),
        ),
      );
      expect(out.existsSync(), isFalse);
      expect(File('${dir.path}/evil.txt').existsSync(), isFalse);
    },
  );

  test('limits: archive size, total size, entry count', () async {
    final z = zipOf({'a.bin': List.filled(5000, 1)});
    await expectLater(
      const ZipTool(
        maxArchiveBytes: 10,
      ).extract(z, Directory('${dir.path}/o1')),
      throwsA(
        isA<ZipException>().having((e) => e.failure, 'f', ZipFailure.tooLarge),
      ),
    );
    await expectLater(
      const ZipTool(maxTotalBytes: 100).extract(z, Directory('${dir.path}/o2')),
      throwsA(
        isA<ZipException>().having((e) => e.failure, 'f', ZipFailure.tooLarge),
      ),
    );
    final many = zipOf({
      for (var i = 0; i < 5; i++) 'f$i': [i],
    });
    await expectLater(
      const ZipTool(maxEntries: 3).extract(many, Directory('${dir.path}/o3')),
      throwsA(
        isA<ZipException>().having(
          (e) => e.failure,
          'f',
          ZipFailure.tooManyFiles,
        ),
      ),
    );
  });

  test('a file that is not a zip is refused', () async {
    final f = File('${dir.path}/x.zip')..writeAsStringSync('hello, not a zip');
    await expectLater(
      const ZipTool().extract(f, Directory('${dir.path}/o')),
      throwsA(
        isA<ZipException>().having((e) => e.failure, 'f', ZipFailure.notZip),
      ),
    );
  });

  test(
    'compress then extract returns the same files; duplicate names are kept apart',
    () async {
      final a = File('${dir.path}/one.txt')..writeAsStringSync('first');
      Directory('${dir.path}/b').createSync();
      final b = File('${dir.path}/b/one.txt')..writeAsStringSync('second');
      final out = File('${dir.path}/pack.zip');
      expect(await const ZipTool().compress([a, b], out), 2);
      final dest = Directory('${dir.path}/dest');
      await const ZipTool().extract(out, dest);
      expect(File('${dest.path}/one.txt').readAsStringSync(), 'first');
      expect(File('${dest.path}/one (1).txt').readAsStringSync(), 'second');
    },
  );

  test('compress refuses more than the size limit', () async {
    final a = File('${dir.path}/big.bin')
      ..writeAsBytesSync(List.filled(1000, 1));
    await expectLater(
      const ZipTool(
        maxArchiveBytes: 100,
      ).compress([a], File('${dir.path}/o.zip')),
      throwsA(isA<ZipException>()),
    );
  });
}
