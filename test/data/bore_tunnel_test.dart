import 'dart:convert';
import 'dart:io';

import 'package:cloudora/data/io/public_tunnel.dart';
import 'package:flutter_test/flutter_test.dart';

/// A tiny bore server: answers Hello, announces one Connection, and bridges
/// the visitor to the accepted client socket.
void main() {
  test('BoreTunnel announces the public port and forwards a visitor', () async {
    final local = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    local.listen((r) {
      r.response
        ..write('hello-from-local')
        ..close();
    });
    final control = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final visitorPort = await ServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    Socket? controlSocket;
    final pending = <String, Socket>{};
    control.listen((s) {
      final buf = <int>[];
      var first = true;
      Socket? bridge;
      s.listen((chunk) {
        // After Accept the control socket carries the visitor's bytes.
        if (bridge != null) {
          bridge!.add(chunk);
          return;
        }
        buf.addAll(chunk);
        final i = buf.indexOf(0);
        if (i < 0) return;
        final msg = jsonDecode(utf8.decode(buf.sublist(0, i))) as Map;
        final rest = buf.sublist(i + 1);
        if (first && msg.containsKey('Hello')) {
          first = false;
          controlSocket = s;
          s.add(utf8.encode('{"Hello":${visitorPort.port}}\u0000'));
        } else if (msg.containsKey('Accept')) {
          final visitor = pending.remove(msg['Accept']);
          if (visitor != null) {
            bridge = visitor;
            visitor.listen(
              s.add,
              onDone: s.destroy,
              onError: (_) => s.destroy(),
            );
            if (rest.isNotEmpty) visitor.add(rest);
          }
        }
      }, onDone: () => bridge?.destroy());
    });
    visitorPort.listen((v) {
      pending['abc'] = v;
      controlSocket!.add(utf8.encode('{"Connection":"abc"}\u0000'));
    });

    final tunnel = BoreTunnel(host: '127.0.0.1', controlPort: control.port);
    final base = await tunnel.start(local.port);
    expect(base, 'http://127.0.0.1:${visitorPort.port}');

    final client = HttpClient();
    final res = await (await client.getUrl(Uri.parse(base!))).close();
    expect(await res.transform(utf8.decoder).join(), 'hello-from-local');
    client.close(force: true);

    await tunnel.stop();
    await control.close();
    await visitorPort.close();
    await local.close(force: true);
  });

  test('BoreTunnel returns null when the relay is unreachable', () async {
    final tunnel = BoreTunnel(host: '127.0.0.1', controlPort: 1);
    expect(await tunnel.start(80), isNull);
  });
}
