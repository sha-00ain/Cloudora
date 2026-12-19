import 'dart:io';

import '../../data/io/download_directory.dart';
import '../../data/io/pdf_renderer.dart';
import '../../domain/chat/chat_export.dart';
import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';

/// Result of an export.
final class ExportResult {
  const ExportResult(this.path, this.count, {this.truncated = false});
  final String path;
  final int count;

  /// More history exists than [ChatExportAction.maxMessages].
  final bool truncated;
}

/// Writes the chat's history to a text or HTML file in the download folder.
/// Only message text and file names are exported, not the media itself.
class ChatExportAction {
  ChatExportAction(
    this.gateway, {
    Future<String> Function()? directory,
    this.maxMessages = 5000,
    PdfRenderer? pdf,
  }) : _directory = directory ?? defaultDownloadDirectory,
       _pdf = pdf ?? const FlutterPdfRenderer();

  final PdfRenderer _pdf;

  final ChatGateway gateway;
  final Future<String> Function() _directory;
  final int maxMessages;

  static String safeName(String title) {
    final s = title.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
    return s.isEmpty ? 'chat' : (s.length > 60 ? s.substring(0, 60) : s);
  }

  Future<ExportResult> run(
    int chatId,
    String title,
    ExportFormat format, {
    DateTime? now,
  }) async {
    final all = <ChatMessage>[];
    var before = 0;
    var truncated = false;
    while (true) {
      final page = await gateway.history(
        chatId,
        beforeMessageId: before,
        limit: 100,
      );
      if (page.isEmpty) break;
      all.addAll(page);
      before = page.map((m) => m.id).reduce((a, b) => a < b ? a : b);
      if (all.length >= maxMessages) {
        truncated = page.length == 100;
        break;
      }
      if (page.length < 100) break;
    }
    final kept = all.length > maxMessages ? all.sublist(0, maxMessages) : all;
    final at = now ?? DateTime.now();
    final day =
        '${at.year}${at.month.toString().padLeft(2, '0')}${at.day.toString().padLeft(2, '0')}';
    final ext = switch (format) {
      ExportFormat.html => 'html',
      ExportFormat.pdf => 'pdf',
      ExportFormat.text => 'txt',
    };
    final dir = await _directory();
    var path = '$dir/${safeName(title)}-$day.$ext';
    for (var i = 1; await File(path).exists(); i++) {
      path = '$dir/${safeName(title)}-$day ($i).$ext';
    }
    if (format == ExportFormat.pdf) {
      await File(
        path,
      ).writeAsBytes(await _pdf.render(title, ChatTranscript.blocks(kept)));
    } else {
      final content = format == ExportFormat.html
          ? ChatTranscript.html(kept, title: title)
          : ChatTranscript.text(kept, title: title);
      await File(path).writeAsString(content);
    }
    return ExportResult(path, kept.length, truncated: truncated);
  }
}
