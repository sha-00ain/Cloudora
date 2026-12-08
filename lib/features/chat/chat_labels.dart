import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';

/// Text shown in the chat list for a chat's newest message.
String lastMessageLabel(AppLocalizations l, ChatSummary c) {
  final text = c.lastText.replaceAll('\n', ' ').trim();
  final kind = c.lastKind;
  if (kind == null) return '';
  final label = switch (kind) {
    MessageKind.text => '',
    MessageKind.photo => l.chatPhoto,
    MessageKind.video => l.chatVideo,
    MessageKind.audio => l.chatAudio,
    MessageKind.voice => l.chatVoice,
    MessageKind.document => l.chatFile,
    MessageKind.sticker => l.chatSticker,
    MessageKind.other => l.chatUnsupported,
  };
  if (label.isEmpty) return text;
  return text.isEmpty ? label : '$label · $text';
}

String chatTitle(AppLocalizations l, ChatSummary c) =>
    c.kind == ChatKind.savedMessages ? l.chatSaved : c.title;

String initialsOf(String title) {
  final parts = title
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  final first = String.fromCharCode(parts.first.runes.first);
  if (parts.length == 1) return first.toUpperCase();
  return (first + String.fromCharCode(parts[1].runes.first)).toUpperCase();
}

String formatDuration(int seconds) {
  final m = seconds ~/ 60;
  final s = seconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// Time for today, "Yesterday", otherwise the date.
String formatChatTime(AppLocalizations l, DateTime when, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final d = when.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return '${two(d.hour)}:${two(d.minute)}';
  if (diff == 1) return l.chatYesterday;
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

/// Heading above a run of messages from the same day.
String formatDayHeader(AppLocalizations l, DateTime when, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final d = when.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  final diff = DateTime(
    n.year,
    n.month,
    n.day,
  ).difference(DateTime(d.year, d.month, d.day)).inDays;
  if (diff == 0) return l.chatToday;
  if (diff == 1) return l.chatYesterday;
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

String formatClock(DateTime when) {
  final d = when.toLocal();
  return '${d.hour.toString().padLeft(2, '0')}:'
      '${d.minute.toString().padLeft(2, '0')}';
}
