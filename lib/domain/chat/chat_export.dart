import 'chat_models.dart';

enum ExportFormat { text, html, pdf }

/// Turns loaded messages into a plain-text or HTML transcript. Pure.
abstract final class ChatTranscript {
  static String _two(int n) => n.toString().padLeft(2, '0');

  static String stamp(DateTime d) =>
      '${d.year}-${_two(d.month)}-${_two(d.day)} ${_two(d.hour)}:${_two(d.minute)}';

  /// What a message shows, in words that do not need the media itself.
  static String body(ChatMessage m) {
    final label = switch (m.kind) {
      MessageKind.text => '',
      MessageKind.photo => '[Photo]',
      MessageKind.video => '[Video]',
      MessageKind.audio => '[Audio]',
      MessageKind.voice => '[Voice message]',
      MessageKind.document => '[File: ${m.attachment?.name ?? ''}]',
      _ => '[Message]',
    };
    if (label.isEmpty) return m.text;
    return m.text.isEmpty ? label : '$label ${m.text}';
  }

  static String _who(ChatMessage m, String me) =>
      m.outgoing ? me : (m.senderName.isEmpty ? '?' : m.senderName);

  /// [messages] may be in any order; the transcript is oldest first.
  static String text(
    List<ChatMessage> messages, {
    required String title,
    String me = 'Me',
  }) {
    final sorted = [...messages]..sort((a, b) => a.date.compareTo(b.date));
    final b = StringBuffer('$title\n${'=' * title.length}\n');
    for (final m in sorted) {
      b.writeln(
        '[${stamp(m.date)}] ${_who(m, me)}: ${body(m).replaceAll('\n', '\n    ')}',
      );
    }
    return b.toString();
  }

  static String escape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');

  static String html(
    List<ChatMessage> messages, {
    required String title,
    String me = 'Me',
  }) {
    final sorted = [...messages]..sort((a, b) => a.date.compareTo(b.date));
    final b = StringBuffer()
      ..writeln('<!doctype html><html><head><meta charset="utf-8">')
      ..writeln('<title>${escape(title)}</title>')
      ..writeln(
        '<style>body{font-family:sans-serif;max-width:720px;margin:2rem auto;padding:0 1rem}'
        '.m{margin:.6rem 0;padding:.5rem .8rem;border-radius:8px;background:#eef}'
        '.o{background:#dfd}.t{color:#666;font-size:.8em}</style></head><body>',
      )
      ..writeln('<h1>${escape(title)}</h1>');
    for (final m in sorted) {
      b.writeln(
        '<div class="m${m.outgoing ? ' o' : ''}"><b>${escape(_who(m, me))}</b> '
        '<span class="t">${stamp(m.date)}</span><br>'
        '${escape(body(m)).replaceAll('\n', '<br>')}</div>',
      );
    }
    b.writeln('</body></html>');
    return b.toString();
  }

  /// One text block per message for the PDF export (oldest first).
  static List<String> blocks(List<ChatMessage> messages, {String me = 'Me'}) {
    final sorted = [...messages]..sort((a, b) => a.date.compareTo(b.date));
    return [
      for (final m in sorted) '${_who(m, me)}  ·  ${stamp(m.date)}\n${body(m)}',
    ];
  }
}
