/// Telegram-style inline markers the composer understands:
/// `**bold**`, `__italic__`, `^^underline^^`, `~~strike~~`, `||spoiler||`
/// and `` `mono` ``. Everything else is sent exactly as typed.
const _markers = <String, String>{
  '**': 'b',
  '__': 'i',
  '^^': 'u',
  '~~': 's',
  '||': 'tg-spoiler',
  '`': 'code',
};

String _escape(String s) =>
    s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

/// Turns marker text into the HTML TDLib's `parseTextEntities` reads, or
/// returns `null` when the text has no complete marker pair (then it is sent
/// as plain text).
String? markersToHtml(String text) {
  final out = StringBuffer();
  var any = false;
  var i = 0;
  while (i < text.length) {
    String? hit;
    for (final m in _markers.keys) {
      if (text.startsWith(m, i)) {
        hit = m;
        break;
      }
    }
    if (hit == null) {
      out.write(_escape(text[i]));
      i++;
      continue;
    }
    final close = text.indexOf(hit, i + hit.length);
    final inner = close < 0 ? null : text.substring(i + hit.length, close);
    if (inner == null || inner.isEmpty || inner.trim().isEmpty) {
      out.write(_escape(hit));
      i += hit.length;
      continue;
    }
    final tag = _markers[hit]!;
    // Mono text is literal; the other kinds may contain a nested marker.
    final body = hit == '`'
        ? _escape(inner)
        : (markersToHtml(inner) ?? _escape(inner));
    out.write('<$tag>$body</$tag>');
    any = true;
    i = close + hit.length;
  }
  return any ? out.toString() : null;
}

/// Wraps the selected part of [text] with [marker] (or inserts an empty pair
/// at the cursor). Returns the new text and the new selection.
({String text, int start, int end}) applyMarker(
  String text,
  int start,
  int end,
  String marker,
) {
  final a = start < end ? start : end;
  final b = start < end ? end : start;
  if (a < 0) {
    final t = '$text$marker$marker';
    return (
      text: t,
      start: text.length + marker.length,
      end: text.length + marker.length,
    );
  }
  final t =
      '${text.substring(0, a)}$marker${text.substring(a, b)}$marker${text.substring(b)}';
  return (text: t, start: a + marker.length, end: b + marker.length);
}
