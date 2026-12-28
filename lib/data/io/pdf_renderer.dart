import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Builds a PDF from plain text blocks.
///
/// The text is laid out with Flutter's own text engine (so Bangla conjuncts and
/// emoji are shaped correctly by the phone's fonts) and each page is stored in
/// the PDF as a picture. The result prints and shares well, but its text cannot
/// be selected or searched; use the .txt export for that.
abstract interface class PdfRenderer {
  Future<Uint8List> render(String title, List<String> blocks);
}

class FlutterPdfRenderer implements PdfRenderer {
  const FlutterPdfRenderer({
    this.pageWidth = 1240,
    this.pageHeight = 1754,
    this.margin = 90,
  });

  final int pageWidth;
  final int pageHeight;
  final int margin;

  /// Splits [blocks] into pages by measured height. Exposed for tests.
  List<List<({TextPainter painter, double gap})>> paginate(
    String title,
    List<String> blocks,
  ) {
    final width = (pageWidth - 2 * margin).toDouble();
    final maxY = (pageHeight - 2 * margin).toDouble();
    TextPainter make(String text, TextStyle style) => TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: width);

    const body = TextStyle(
      color: Color(0xFF111111),
      fontSize: 26,
      height: 1.35,
    );
    const head = TextStyle(
      color: Color(0xFF111111),
      fontSize: 40,
      fontWeight: FontWeight.w700,
    );
    final pages = <List<({TextPainter painter, double gap})>>[[]];
    var y = 0.0;
    void add(TextPainter p, double gap) {
      if (y + p.height > maxY && pages.last.isNotEmpty) {
        pages.add([]);
        y = 0;
      }
      pages.last.add((painter: p, gap: gap));
      y += p.height + gap;
    }

    add(make(title, head), 24);
    for (final b in blocks) {
      add(make(b, body), 14);
    }
    return pages;
  }

  @override
  Future<Uint8List> render(String title, List<String> blocks) async {
    final pages = paginate(title, blocks);
    final doc = pw.Document(title: title);
    for (final page in pages) {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(
        recorder,
        ui.Rect.fromLTWH(0, 0, pageWidth.toDouble(), pageHeight.toDouble()),
      );
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, pageWidth.toDouble(), pageHeight.toDouble()),
        ui.Paint()..color = const Color(0xFFFFFFFF),
      );
      var y = margin.toDouble();
      for (final item in page) {
        item.painter.paint(canvas, ui.Offset(margin.toDouble(), y));
        y += item.painter.height + item.gap;
      }
      final image = await recorder.endRecording().toImage(
        pageWidth,
        pageHeight,
      );
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) throw StateError('Could not draw a PDF page');
      final bytes = data.buffer.asUint8List();
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Image(pw.MemoryImage(bytes), fit: pw.BoxFit.fill),
        ),
      );
    }
    return doc.save();
  }
}
