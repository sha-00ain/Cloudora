import 'package:cloudora/domain/chat/text_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('markersToHtml', () {
    test('plain text stays plain', () {
      expect(markersToHtml('hello'), isNull);
      expect(markersToHtml('5 ** 3'), isNull);
      expect(markersToHtml('**'), isNull);
      expect(markersToHtml('** **'), isNull);
    });

    test('pairs become tags and the rest is escaped', () {
      expect(markersToHtml('**hi**'), '<b>hi</b>');
      expect(markersToHtml('a < b **x** & c'), 'a &lt; b <b>x</b> &amp; c');
      expect(
        markersToHtml('__i__ ~~s~~ ^^u^^ ||p||'),
        '<i>i</i> <s>s</s> <u>u</u> <tg-spoiler>p</tg-spoiler>',
      );
    });

    test('kinds nest, mono is literal', () {
      expect(markersToHtml('**a __b__ c**'), '<b>a <i>b</i> c</b>');
      expect(markersToHtml('`a**b`'), '<code>a**b</code>');
    });
  });

  group('applyMarker', () {
    test('wraps the selection', () {
      final r = applyMarker('hello world', 0, 5, '**');
      expect(r.text, '**hello** world');
      expect((r.start, r.end), (2, 7));
    });

    test('works with a reversed selection and with no selection', () {
      expect(applyMarker('ab', 2, 0, '__').text, '__ab__');
      final r = applyMarker('ab', -1, -1, '`');
      expect(r.text, 'ab``');
      expect(r.start, 3);
    });
  });
}
