import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Makes a local HTTP port reachable from the whole internet.
abstract class PublicTunnel {
  /// The public base URL (no trailing slash), or null when it could not start.
  Future<String?> start(int localPort);

  Future<void> stop();

  /// Fires if the tunnel drops after it started.
  Stream<void> get dropped;
}

/// A tunnel over the open `bore` protocol (github.com/ekzhang/bore), written
/// in plain Dart so it works on Android and Windows alike. The relay only
/// forwards bytes; use your own `bore server` by setting [host]. The public
/// address is `http://host:port` (plain HTTP, no TLS).
class BoreTunnel implements PublicTunnel {
  BoreTunnel({this.host = 'bore.pub', this.controlPort = 7835});

  final String host;
  final int controlPort;
  Socket? _control;
  var _stopped = false;
  final _dropped = StreamController<void>.broadcast();
  final _open = <Socket>{};

  @override
  Stream<void> get dropped => _dropped.stream;

  @override
  Future<String?> start(int localPort) async {
    try {
      // ignore: close_sinks
      final socket = await Socket.connect(
        host,
        controlPort,
        timeout: const Duration(seconds: 12),
      );
      socket.setOption(SocketOption.tcpNoDelay, true);
      _control = socket;
      socket.add(utf8.encode('{"Hello":0}\u0000'));
      final ready = Completer<int?>();
      final buffer = <int>[];
      socket.listen(
        (chunk) {
          for (final b in chunk) {
            if (b != 0) {
              buffer.add(b);
              continue;
            }
            final text = utf8.decode(buffer, allowMalformed: true);
            buffer.clear();
            _onMessage(text, localPort, ready);
          }
        },
        onDone: () {
          if (!ready.isCompleted) ready.complete(null);
          if (!_stopped) _dropped.add(null);
        },
        onError: (Object _) {
          if (!ready.isCompleted) ready.complete(null);
          if (!_stopped) _dropped.add(null);
        },
        cancelOnError: true,
      );
      final remote = await ready.future.timeout(
        const Duration(seconds: 12),
        onTimeout: () => null,
      );
      if (remote == null) {
        await stop();
        return null;
      }
      return 'http://$host:$remote';
    } on Object {
      await stop();
      return null;
    }
  }

  void _onMessage(String text, int localPort, Completer<int?> ready) {
    Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return;
    }
    if (json is Map) {
      final hello = json['Hello'];
      if (hello is int && !ready.isCompleted) ready.complete(hello);
      final conn = json['Connection'];
      if (conn is String) unawaited(_accept(conn, localPort));
      if (json['Error'] != null && !ready.isCompleted) ready.complete(null);
    }
  }

  Future<void> _accept(String id, int localPort) async {
    Socket? remote;
    Socket? local;
    try {
      remote = await Socket.connect(
        host,
        controlPort,
        timeout: const Duration(seconds: 10),
      );
      local = await Socket.connect(InternetAddress.loopbackIPv4, localPort);
      _open
        ..add(remote)
        ..add(local);
      remote.add(utf8.encode('{"Accept":"$id"}\u0000'));
      unawaited(
        remote
            .addStream(local)
            .whenComplete(() => remote?.destroy())
            .catchError((Object _) {}),
      );
      unawaited(
        local
            .addStream(remote)
            .whenComplete(() => local?.destroy())
            .catchError((Object _) {}),
      );
    } on Object {
      remote?.destroy();
      local?.destroy();
    }
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _control?.destroy();
    _control = null;
    for (final s in _open.toList()) {
      s.destroy();
    }
    _open.clear();
  }
}

/// Cloudflare "quick tunnel" through the `cloudflared` program (Windows).
/// Gives an HTTPS address on trycloudflare.com. The program is downloaded once
/// from Cloudflare's official releases into the app's own folder.
class CloudflaredTunnel implements PublicTunnel {
  Process? _process;
  var _stopped = false;
  final _dropped = StreamController<void>.broadcast();

  static bool get supported => Platform.isWindows;

  @override
  Stream<void> get dropped => _dropped.stream;

  Future<String?> _binary() async {
    final dir = Directory(
      p.join((await getApplicationSupportDirectory()).path, 'tools'),
    );
    await dir.create(recursive: true);
    final file = File(p.join(dir.path, 'cloudflared.exe'));
    if (await file.exists() && await file.length() > 1000000) return file.path;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(
        Uri.parse(
          'https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-windows-amd64.exe',
        ),
      );
      final res = await req.close();
      if (res.statusCode != 200) return null;
      final tmp = File('${file.path}.part');
      await res.pipe(tmp.openWrite());
      await tmp.rename(file.path);
      return file.path;
    } on Object {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<String?> start(int localPort) async {
    if (!supported) return null;
    try {
      final exe = await _binary();
      if (exe == null) return null;
      final proc = await Process.start(exe, [
        'tunnel',
        '--url',
        'http://127.0.0.1:$localPort',
        '--no-autoupdate',
      ]);
      _process = proc;
      final found = Completer<String?>();
      final re = RegExp(r'https://[a-z0-9-]+\.trycloudflare\.com');
      void scan(List<int> data) {
        final m = re.firstMatch(utf8.decode(data, allowMalformed: true));
        if (m != null && !found.isCompleted) found.complete(m.group(0));
      }

      proc.stderr.listen(scan, onError: (Object _) {});
      proc.stdout.listen(scan, onError: (Object _) {});
      unawaited(
        proc.exitCode.then((_) {
          if (!found.isCompleted) found.complete(null);
          if (!_stopped) _dropped.add(null);
        }),
      );
      final url = await found.future.timeout(
        const Duration(seconds: 45),
        onTimeout: () => null,
      );
      if (url == null) await stop();
      return url;
    } on Object {
      await stop();
      return null;
    }
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _process?.kill();
    _process = null;
  }
}
