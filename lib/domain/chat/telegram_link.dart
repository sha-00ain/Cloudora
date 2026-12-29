/// A link that points at a Telegram chat.
sealed class TelegramLink {
  const TelegramLink();
}

/// `t.me/+hash`, `t.me/joinchat/hash`, `tg://join?invite=hash`.
final class InviteLink extends TelegramLink {
  const InviteLink(this.hash);

  final String hash;

  String get url => 'https://t.me/+$hash';
}

/// `t.me/name`, `t.me/name/123`, `tg://resolve?domain=name`.
final class PublicLink extends TelegramLink {
  const PublicLink(this.username, {this.messageId});

  final String username;
  final int? messageId;
}

final _name = RegExp(r'^[A-Za-z][A-Za-z0-9_]{3,31}$');
final _hash = RegExp(r'^[A-Za-z0-9_-]{8,}$');

/// First path words of t.me that are tools, not chats.
const _notChats = {
  'proxy',
  'socks',
  'addstickers',
  'addemoji',
  'addtheme',
  'setlanguage',
  'share',
  'login',
  'confirmphone',
  'contact',
  'iv',
  'c',
  'boost',
  'giftcode',
  'invoice',
  'm',
  'bg',
  'addlist',
  'telegrampassport',
  'joinchat',
};

/// Reads a Telegram chat link; `null` when [uri] is something else (a normal
/// web address, a proxy or sticker link, ...).
TelegramLink? parseTelegramLink(Uri uri) {
  final scheme = uri.scheme.toLowerCase();
  if (scheme == 'tg') {
    if (uri.host == 'join') {
      final h = uri.queryParameters['invite'];
      return h != null && _hash.hasMatch(h) ? InviteLink(h) : null;
    }
    if (uri.host == 'resolve') {
      final d = uri.queryParameters['domain'];
      if (d == null || !_name.hasMatch(d)) return null;
      return PublicLink(
        d,
        messageId: int.tryParse(uri.queryParameters['post'] ?? ''),
      );
    }
    return null;
  }
  if (scheme != 'http' && scheme != 'https') return null;
  final host = uri.host.toLowerCase().replaceFirst('www.', '');
  if (host != 't.me' && host != 'telegram.me' && host != 'telegram.dog') {
    return null;
  }
  final seg = [
    for (final s in uri.pathSegments)
      if (s.isNotEmpty) s,
  ];
  if (seg.isEmpty) return null;
  final first = seg.first;
  if (first.startsWith('+')) {
    final h = first.substring(1);
    return _hash.hasMatch(h) ? InviteLink(h) : null;
  }
  if (first == 'joinchat') {
    return seg.length > 1 && _hash.hasMatch(seg[1]) ? InviteLink(seg[1]) : null;
  }
  if (_notChats.contains(first.toLowerCase()) || !_name.hasMatch(first)) {
    return null;
  }
  return PublicLink(
    first,
    messageId: seg.length > 1 ? int.tryParse(seg[1]) : null,
  );
}
