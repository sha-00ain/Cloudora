import 'dart:io';

import 'package:cloudora/data/io/file_splitter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a big file is cut into parts and joins back identically', () async {
    final dir = await Directory.systemTemp.createTemp('splitter_test_');
    addTearDown(() => dir.delete(recursive: true));
    final src = File('${dir.path}/movie.bin');
    final data = List<int>.generate(2500, (i) => i % 251);
    await src.writeAsBytes(data);

    final parts = await splitFile(src.path, partBytes: 1000);
    expect(parts.length, 3);
    expect(parts.first.endsWith('movie.bin.part001'), isTrue);
    expect(await File(parts.last).length(), 500);

    final joined = '${dir.path}/joined.bin';
    await joinParts(parts, joined);
    expect(await File(joined).readAsBytes(), data);
    await Directory(File(parts.first).parent.path).delete(recursive: true);
  });

  test('a small file is left alone', () async {
    final dir = await Directory.systemTemp.createTemp('splitter_test_');
    addTearDown(() => dir.delete(recursive: true));
    final src = File('${dir.path}/a.txt')..writeAsStringSync('hi');
    expect(await splitFile(src.path, partBytes: 1000), [src.path]);
  });

  test('part names are numbered', () {
    expect(partName('a.zip', 0), 'a.zip.part001');
    expect(partName('a.zip', 11), 'a.zip.part012');
  });

  test('parts are ordered and a missing part is noticed', () {
    final plan = planJoin([
      '/d/a.zip.part002',
      '/d/a.zip.part001',
      '/d/a.zip.part003',
    ]);
    expect(plan?.ordered.first, '/d/a.zip.part001');
    expect(plan?.output, '/d/a.zip');
    expect(planJoin(['/d/a.zip.part001', '/d/a.zip.part003']), isNull);
    expect(planJoin(['/d/a.zip.part001', '/d/b.zip.part002']), isNull);
    expect(planJoin(['/d/a.zip']), isNull);
  });
}
