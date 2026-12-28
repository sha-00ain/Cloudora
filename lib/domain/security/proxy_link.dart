import 'security_gateway.dart';

/// A proxy read from a `tg://proxy`, `tg://socks`, `t.me/proxy` or
/// `t.me/socks` link.
final class ProxyLink {
  const ProxyLink({
    required this.server,
    required this.port,
    required this.kind,
    this.username = '',
    this.password = '',
    this.secret = '',
  });

  final String server;
  final int port;
  final ProxyKind kind;
  final String username;
  final String password;
  final String secret;
}

/// Reads a shared proxy link; `null` when it is not one Telegram can use.
/// VMess, Shadowsocks and similar links need their own client and are not
/// supported by Telegram's connection layer.
ProxyLink? parseProxyLink(String input) {
  final text = input.trim();
  final uri = Uri.tryParse(text);
  if (uri == null) return null;
  final String? kindName;
  if (uri.scheme == 'tg' && (uri.host == 'proxy' || uri.host == 'socks')) {
    kindName = uri.host;
  } else if ((uri.scheme == 'https' || uri.scheme == 'http') &&
      (uri.host == 't.me' || uri.host == 'telegram.me') &&
      uri.pathSegments.length == 1 &&
      (uri.pathSegments.first == 'proxy' ||
          uri.pathSegments.first == 'socks')) {
    kindName = uri.pathSegments.first;
  } else {
    return null;
  }
  final q = uri.queryParameters;
  final server = q['server'] ?? '';
  final port = int.tryParse(q['port'] ?? '');
  if (server.isEmpty || port == null || port <= 0 || port > 65535) return null;
  if (kindName == 'proxy') {
    final secret = q['secret'] ?? '';
    if (secret.isEmpty) return null;
    return ProxyLink(
      server: server,
      port: port,
      kind: ProxyKind.mtproto,
      secret: secret,
    );
  }
  return ProxyLink(
    server: server,
    port: port,
    kind: ProxyKind.socks5,
    username: q['user'] ?? '',
    password: q['pass'] ?? '',
  );
}
