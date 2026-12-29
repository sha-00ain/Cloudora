import 'package:cloudora/domain/index/caption_codec.dart';
import 'package:cloudora/domain/index/entry_names.dart';
import 'package:cloudora/domain/index/index_exceptions.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('validateEntryName', () {
    test('trims and accepts ordinary and Unicode names', () {
      expect(validateEntryName('  report.pdf '), 'report.pdf');
      expect(validateEntryName('ছবি 2026'), 'ছবি 2026');
    });

    test('rejects empty, dot names, separators and control characters', () {
      for (final bad in [
        '',
        '   ',
        '.',
        '..',
        'a/b',
        r'a\b',
        'a\nb',
        'a\x00b',
      ]) {
        expect(
          () => validateEntryName(bad),
          throwsA(isA<InvalidNameException>()),
          reason: 'name: ${bad.codeUnits}',
        );
      }
    });

    test('rejects names over the length limit', () {
      expect(validateEntryName('a' * maxEntryNameLength), isNotEmpty);
      expect(
        () => validateEntryName('a' * (maxEntryNameLength + 1)),
        throwsA(isA<InvalidNameException>()),
      );
    });
  });

  group('uniqueName', () {
    test('returns the name unchanged when free', () {
      expect(uniqueName('a.txt', (_) => false), 'a.txt');
    });

    test('adds a counter before the extension', () {
      final taken = {'a.txt', 'a (2).txt'};
      expect(uniqueName('a.txt', taken.contains), 'a (3).txt');
    });

    test('handles names without extension and dotfiles', () {
      expect(uniqueName('notes', {'notes'}.contains), 'notes (2)');
      expect(uniqueName('.env', {'.env'}.contains), '.env (2)');
    });

    test('result still respects the length limit', () {
      final long = 'a' * maxEntryNameLength;
      final result = uniqueName(long, {long}.contains);
      expect(result.length, lessThanOrEqualTo(maxEntryNameLength));
      expect(result, isNot(long));
      expect(validateEntryName(result), result);
    });
  });

  group('folder paths', () {
    test('split and join', () {
      expect(splitFolderPath('/'), <String>[]);
      expect(splitFolderPath('/Docs/Work'), ['Docs', 'Work']);
      expect(splitFolderPath('/Docs//Work/'), ['Docs', 'Work']);
      expect(joinFolderPath(['Docs', 'Work']), '/Docs/Work');
      expect(joinFolderPath([]), '/');
    });

    test('relative paths and bad segments are rejected', () {
      expect(splitFolderPath('Docs'), isNull);
      expect(splitFolderPath('/a/../b'), isNull);
      expect(splitFolderPath('/a/.'), isNull);
    });
  });

  group('caption codec', () {
    test('round trip', () {
      final caption = encodeCaption(['Docs', 'Work']);
      expect(caption, startsWith(captionPrefix));
      expect(decodeCaption(caption), ['Docs', 'Work']);
      expect(decodeCaption(encodeCaption([])), <String>[]);
    });

    test('tolerates surrounding whitespace', () {
      expect(decodeCaption('  ${encodeCaption(['A'])}\n'), ['A']);
    });

    test('anything else is "unfiled" (null), never an error', () {
      for (final junk in [
        '',
        'holiday photos',
        'cloudora:v1 not json',
        'cloudora:v1 []',
        'cloudora:v1 {"p": 5}',
        'cloudora:v1 {"p": "relative"}',
        'cloudora:v1 {"p": "/a/../b"}',
        'cloudora:v2 {"p": "/a"}',
      ]) {
        expect(decodeCaption(junk), isNull, reason: junk);
      }
    });

    test('names with quotes and Unicode survive', () {
      final segments = ['He said "hi"', 'ফোল্ডার'];
      expect(decodeCaption(encodeCaption(segments)), segments);
    });
  });
}
