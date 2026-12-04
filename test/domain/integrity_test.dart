import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/domain/index/integrity.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/index_harness.dart';

void main() {
  late IndexHarness h;
  setUp(() => h = IndexHarness());
  tearDown(() => h.dispose());

  group('IntegrityReport', () {
    test('finds missing and empty files; trashed files are ignored', () async {
      final ok = await h.addFile('ok.txt', message: 1);
      final gone = await h.addFile('gone.txt', message: 2);
      final empty = await h.addFile('empty.txt', message: 3, size: 0);
      final trashed = await h.addFile('old.txt', message: 4, size: 0);
      await h.files.setState(gone.id, FileState.missing);
      await h.files.trash(trashed.id);

      final r = IntegrityReport.of(await h.files.all());
      expect(r.checked, 3);
      expect(r.missing.map((f) => f.id), [gone.id]);
      expect(r.zeroSize.map((f) => f.id), [empty.id]);
      expect(r.problems, 2);
      expect(r.healthy, isFalse);
      expect(ok.id, isNot(anyOf(gone.id, empty.id)));
    });

    test('a clean index is healthy', () async {
      await h.addFile('a', message: 1);
      final r = IntegrityReport.of(await h.files.all());
      expect(r.healthy, isTrue);
      expect(r.checked, 1);
    });
  });

  group('FileNotes', () {
    test('write, read, clear and list files with notes', () async {
      final notes = FileNotes(h.db);
      expect(await notes.read('a'), '');
      expect(await notes.write('a', '  remember this \n'), 'remember this');
      expect(await notes.read('a'), 'remember this');
      await notes.write('b', 'x');
      expect(await notes.withNotes(['a', 'b', 'c']), {'a', 'b'});
      expect(await notes.write('a', '   '), '');
      expect(await notes.withNotes(['a', 'b']), {'b'});
    });

    test('long notes are cut to the limit', () async {
      final notes = FileNotes(h.db);
      final stored = await notes.write('a', 'x' * 5000);
      expect(stored.length, FileNotes.maxLength);
    });

    test('summary is the first non-empty line, shortened', () {
      expect(noteSummary('\n\nfirst\nsecond'), 'first');
      expect(noteSummary(''), '');
      expect(noteSummary('y' * 100).length, 81);
    });
  });
}
