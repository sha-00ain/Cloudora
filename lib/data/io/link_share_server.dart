import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../../domain/preview/share_source.dart';
import '../../integrations/telegram/tdlib_media_streamer.dart'
    show parseByteRange;
import 'public_tunnel.dart';

/// One file offered for download through a link.
final class SharedLink {
  SharedLink._({
    required this.token,
    required this.name,
    required this.size,
    required this.expiresAt,
    required this.maxDownloads,
    required Future<ShareSource?> Function() open,
  }) : _open = open;

  final String token;
  final String name;
  final int size;
  final DateTime expiresAt;

  /// 0 = no limit.
  final int maxDownloads;
  final Future<ShareSource?> Function() _open;

  int downloads = 0;

  /// Downloads running right now (a finished link waits for them).
  int active = 0;
  Future<ShareSource?>? _source;

  /// Public address of this link (internet), once a tunnel is up.
  String? publicUrl;

  bool get expired =>
      DateTime.now().isAfter(expiresAt) ||
      (maxDownloads > 0 && downloads >= maxDownloads);

  /// One source per link, shared by every download of this file.
  Future<ShareSource?> _ensureSource() =>
      _source ??= _open().catchError((Object _) => null);

  Future<void> _close() async {
    final f = _source;
    _source = null;
    await (await f)?.close();
  }
}

/// A small web server that lets anyone with the link download a file in a
/// normal browser, without Telegram or Cloudora. The bytes come from Telegram
/// on demand (through the file's [MediaStream]), so nothing is copied first.
///
/// It listens on every network interface of this device only while at least one
/// link is active, so the link works for people on the same Wi-Fi or hotspot
/// (or through a port forward). The app must stay open.
class LinkShareServer {
  LinkShareServer._();

  static final LinkShareServer instance = LinkShareServer._();

  /// How links are published. Set before [share].
  ShareConfig config = const ShareConfig();

  PublicTunnel? _tunnel;
  String? _tunnelBase;
  Future<String?>? _tunnelStarting;

  /// The internet address of this device's server, or null (local only).
  String? get publicBase => _tunnelBase;

  Future<String?> _publicBase() {
    final c = config;
    if (c.customBase.isNotEmpty) {
      return Future.value(c.customBase.replaceAll(RegExp(r'/+$'), ''));
    }
    if (!c.internet) return Future.value(null);
    if (_tunnelBase != null) return Future.value(_tunnelBase);
    return _tunnelStarting ??= _startTunnel().whenComplete(
      () => _tunnelStarting = null,
    );
  }

  Future<String?> _startTunnel() async {
    final port = _server?.port;
    if (port == null) return null;
    final candidates = <PublicTunnel>[
      if (CloudflaredTunnel.supported) CloudflaredTunnel(),
      BoreTunnel(host: config.boreHost.isEmpty ? 'bore.pub' : config.boreHost),
    ];
    for (final t in candidates) {
      final url = await t.start(port);
      if (url != null) {
        _tunnel = t;
        _tunnelBase = url;
        unawaited(
          t.dropped.first.then((_) {
            if (identical(_tunnel, t)) {
              _tunnel = null;
              _tunnelBase = null;
              for (final l in _links.values) {
                l.publicUrl = null;
              }
              _changes.add(null);
            }
          }),
        );
        return url;
      }
    }
    return null;
  }

  final _links = <String, SharedLink>{};
  HttpServer? _server;
  Timer? _sweeper;
  final _changes = StreamController<void>.broadcast();

  /// Fires when a link is added, removed or used up.
  Stream<void> get changes => _changes.stream;

  List<SharedLink> get active => [
    for (final l in _links.values)
      if (!l.expired) l,
  ];

  static String newToken([Random? random]) {
    final r = random ?? Random.secure();
    return base64Url
        .encode([for (var i = 0; i < 18; i++) r.nextInt(256)])
        .replaceAll('=', '');
  }

  /// Creates a link for [name]; [open] is called when someone downloads.
  Future<SharedLink> share({
    required String name,
    required int size,
    required Future<ShareSource?> Function() open,
    Duration lifetime = const Duration(hours: 24),
    int maxDownloads = 0,
  }) async {
    final link = SharedLink._(
      token: newToken(),
      name: name,
      size: size,
      expiresAt: DateTime.now().add(lifetime),
      maxDownloads: maxDownloads,
      open: open,
    );
    await _ensureRunning();
    _links[link.token] = link;
    final base = await _publicBase();
    if (base != null) link.publicUrl = '$base/s/${link.token}';
    _changes.add(null);
    return link;
  }

  Future<void> revoke(String token) async {
    final l = _links.remove(token);
    await l?._close();
    _changes.add(null);
    if (_links.isEmpty) await _stop();
  }

  Future<void> revokeAll() async {
    for (final l in _links.values) {
      await l._close();
    }
    _links.clear();
    _changes.add(null);
    await _stop();
  }

  /// Addresses the link answers on, best first (Wi-Fi / hotspot numbers).
  Future<List<String>> addresses(SharedLink link) async {
    final port = _server?.port;
    if (port == null) return const [];
    final out = <String>[];
    if (link.publicUrl != null) out.add(link.publicUrl!);
    try {
      final all = await NetworkInterface.list(type: InternetAddressType.IPv4);
      for (final i in all) {
        for (final a in i.addresses) {
          if (a.isLoopback || a.isLinkLocal) continue;
          out.add('http://${a.address}:$port/s/${link.token}');
        }
      }
    } on Object {
      // No interface list on this platform: only the local address remains.
    }
    out.add('http://127.0.0.1:$port/s/${link.token}');
    return out;
  }

  Future<void> _ensureRunning() async {
    if (_server != null) return;
    final s = await HttpServer.bind(InternetAddress.anyIPv4, config.port);
    _server = s;
    unawaited(s.forEach(_handle));
    _sweeper = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(_sweep()),
    );
  }

  Future<void> _sweep() async {
    final gone = [
      for (final e in _links.entries)
        if (e.value.expired && e.value.active == 0) e.key,
    ];
    for (final t in gone) {
      await _links.remove(t)?._close();
    }
    if (gone.isNotEmpty) _changes.add(null);
    if (_links.isEmpty) await _stop();
  }

  Future<void> _stop() async {
    await _tunnel?.stop();
    _tunnel = null;
    _tunnelBase = null;
    _sweeper?.cancel();
    _sweeper = null;
    final s = _server;
    _server = null;
    await s?.close(force: true);
  }

  Future<void> _handle(HttpRequest req) async {
    try {
      final seg = req.uri.pathSegments;
      if (req.method != 'GET' && req.method != 'HEAD') {
        await _plain(req, 405, 'Method not allowed');
        return;
      }
      if (seg.length < 2 || (seg[0] != 's' && seg[0] != 'd')) {
        await _plain(req, 404, 'Not found');
        return;
      }
      final link = _links[seg[1]];
      if (link == null || link.expired) {
        await _plain(req, 404, 'This link has expired or was removed.');
        return;
      }
      if (seg[0] == 's') {
        await _page(req, link);
      } else {
        await _download(req, link);
      }
    } on Object {
      try {
        await _plain(req, 500, 'Something went wrong.');
      } on Object {
        // Connection already closed.
      }
    }
  }

  Future<void> _plain(HttpRequest req, int code, String text) async {
    req.response
      ..statusCode = code
      ..headers.contentType = ContentType.text
      ..write(text);
    await req.response.close();
  }

  static String _esc(String s) => const HtmlEscape().convert(s);

  static String sizeText(int bytes) {
    if (bytes < 1024) return '$bytes B';
    const units = ['KB', 'MB', 'GB', 'TB'];
    var v = bytes / 1024;
    var i = 0;
    while (v >= 1024 && i < units.length - 1) {
      v /= 1024;
      i++;
    }
    return '${v.toStringAsFixed(v < 10 ? 1 : 0)} ${units[i]}';
  }

  Future<void> _page(HttpRequest req, SharedLink link) async {
    final html =
        '''<!doctype html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>${_esc(link.name)}</title>
<style>body{font-family:system-ui,sans-serif;margin:0;min-height:100vh;display:grid;place-items:center;background:#0f172a;color:#e2e8f0}
.c{background:#1e293b;border-radius:20px;padding:32px;max-width:420px;width:calc(100% - 48px);text-align:center}
h1{font-size:18px;word-break:break-all}p{color:#94a3b8}
a{display:inline-block;margin-top:12px;background:#38bdf8;color:#0f172a;text-decoration:none;font-weight:600;padding:12px 28px;border-radius:999px}</style>
</head><body><div class="c"><h1>${_esc(link.name)}</h1><p>${sizeText(link.size)}</p>
<a href="/d/${link.token}/${Uri.encodeComponent(link.name)}">Download</a></div></body></html>''';
    req.response
      ..statusCode = 200
      ..headers.contentType = ContentType.html
      ..headers.set('cache-control', 'no-store')
      ..write(html);
    await req.response.close();
  }

  Future<void> _download(HttpRequest req, SharedLink link) async {
    final source = await link._ensureSource();
    if (source == null) {
      await _plain(req, 502, 'The file could not be opened.');
      return;
    }
    final size = source.size;
    (int, int)? range;
    try {
      range = parseByteRange(req.headers.value('range'), size);
    } on FormatException {
      req.response
        ..statusCode = 416
        ..headers.set('content-range', 'bytes */$size');
      await req.response.close();
      return;
    }
    final start = range?.$1 ?? 0;
    final end = range?.$2 ?? size - 1;
    final out = req.response
      ..statusCode = range == null ? 200 : 206
      ..headers.set('accept-ranges', 'bytes')
      ..headers.set('content-type', 'application/octet-stream')
      ..headers.set(
        'content-disposition',
        "attachment; filename*=UTF-8''${Uri.encodeComponent(link.name)}",
      )
      ..headers.set('cache-control', 'no-store')
      ..contentLength = end - start + 1;
    if (range != null) {
      out.headers.set('content-range', 'bytes $start-$end/$size');
    }
    if (req.method == 'HEAD') {
      await out.close();
      return;
    }
    if (start == 0) {
      link.downloads++;
      _changes.add(null);
    }
    link.active++;
    try {
      await out.addStream(source.read(start, end));
      await out.close();
    } on Object {
      // The downloader went away or Telegram stopped answering.
      try {
        await out.close();
      } on Object {
        // already closed
      }
    } finally {
      link.active--;
    }
  }
}

/// How shared links are published.
class ShareConfig {
  const ShareConfig({
    this.internet = true,
    this.port = 0,
    this.customBase = '',
    this.boreHost = '',
  });

  /// Open a tunnel so the link works from anywhere on the internet.
  final bool internet;

  /// Fixed local port (needed for port forwarding); 0 = any free port.
  final int port;

  /// Own public address (reverse proxy, port forward, domain). Skips tunnels.
  final String customBase;

  /// Own bore relay host; empty = the public relay.
  final String boreHost;
}
