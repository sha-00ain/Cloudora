import 'dart:io';

import 'package:cloudora/data/io/pdf_renderer.dart';
import 'package:cloudora/features/chat/chat_export_action.dart';
import 'package:cloudora/domain/chat/chat_export.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_chat_gateway.dart';

void main() {
  const r = FlutterPdfRenderer(pageWidth: 400, pageHeight: 500, margin: 20);

  test('many blocks spread over several pages, the title comes first', () {
    final pages = r.paginate('Title', [
      for (var i = 0; i < 60; i++) 'message number $i with some text',
    ]);
    expect(pages.length, greaterThan(1));
    expect(pages.first.first.painter.text!.toPlainText(), 'Title');
    expect(pages.expand((p) => p).length, 61);
    for (final p in pages) {
      expect(p, isNotEmpty);
    }
  });

  test('an empty chat is one page with the title', () {
    expect(r.paginate('T', const []), hasLength(1));
  });

  testWidgets('render makes a real PDF file, Bangla text included', (
    tester,
  ) async {
    final bytes = await tester.runAsync(
      () => r.render('চ্যাট', [
        'রাহিম · 2026-03-04 10:00\nআসসালামু আলাইকুম',
        'Me\nhello',
      ]),
    );
    expect(bytes, isNotNull);
    expect(String.fromCharCodes(bytes!.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(500));
  });

  testWidgets('export action writes a .pdf through the renderer', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('pdf_export');
    addTearDown(() => dir.deleteSync(recursive: true));
    final g = FakeChatGateway()
      ..pages = [message(2, text: 'two'), message(1, text: 'one')];
    final res = await tester.runAsync(
      () => ChatExportAction(
        g,
        directory: () async => dir.path,
        pdf: r,
      ).run(1, 'C', ExportFormat.pdf, now: DateTime(2026, 3, 4)),
    );
    expect(res!.path, '${dir.path}/C-20260304.pdf');
    expect(File(res.path).readAsBytesSync().take(4), [0x25, 0x50, 0x44, 0x46]);
  });

  test('blocks list messages oldest first', () {
    final b = ChatTranscript.blocks([
      message(2, text: 'b'),
      message(1, text: 'a'),
    ]);
    expect(b.first, contains('a'));
    expect(b.last, contains('b'));
  });
}
