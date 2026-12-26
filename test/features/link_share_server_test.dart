import 'dart:convert';
import 'dart:io';

import 'package:cloudora/data/io/link_share_server.dart';
import 'package:cloudora/domain/preview/share_source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('landing page works, unknown token is 404, revoke clears', () async {
    final s = LinkShareServer.instance;
    s.config = const ShareConfig(internet: false);
    final link = await s.share(name: 'a.txt', size: 3, open: () async => null);
    final urls = await s.addresses(link);
    final local = Uri.parse(urls.last); // 127.0.0.1
    final client = HttpClient();
    final bad = await (await client.getUrl(
      local.replace(path: '/s/nope'),
    )).close();
    await bad.drain<void>();
    expect(bad.statusCode, 404);
    final ok = await (await client.getUrl(local)).close();
    final body = await ok.transform(utf8.decoder).join();
    expect(ok.statusCode, 200);
    expect(body, contains('a.txt'));
    client.close();
    expect(s.active, hasLength(1));
    await s.revokeAll();
    expect(s.active, isEmpty);
  });

  test('tokens are unguessable and unique', () {
    final a = LinkShareServer.newToken();
    final b = LinkShareServer.newToken();
    expect(a, isNot(b));
    expect(a.length, greaterThanOrEqualTo(24));
  });

  test(
    'several downloads and ranges of one link get the right bytes',
    () async {
      final data = List<int>.generate(5000, (i) => i % 251);
      final s = LinkShareServer.instance;
      s.config = const ShareConfig(internet: false);
      var opened = 0;
      final link = await s.share(
        name: 'b.bin',
        size: data.length,
        open: () async {
          opened++;
          return _Mem(data);
        },
      );
      final base = Uri.parse((await s.addresses(link)).last);
      final dl = base.replace(path: '/d/${link.token}/b.bin');
      Future<List<int>> get(String? range) async {
        final c = HttpClient();
        final r = await c.getUrl(dl);
        if (range != null) r.headers.set('range', range);
        final res = await r.close();
        final b = <int>[];
        await for (final chunk in res) {
          b.addAll(chunk);
        }
        c.close(force: true);
        return b;
      }

      final all = await Future.wait([
        get(null),
        get(null),
        get('bytes=100-199'),
        get('bytes=-50'),
      ]);
      expect(all[0], data);
      expect(all[1], data);
      expect(all[2], data.sublist(100, 200));
      expect(all[3], data.sublist(4950));
      expect(opened, 1);
      await s.revokeAll();
    },
  );
}

class _Mem implements ShareSource {
  _Mem(this.data);
  final List<int> data;
  @override
  int get size => data.length;
  @override
  String get mime => 'application/octet-stream';
  @override
  Stream<List<int>> read(int start, int end) async* {
    for (var i = start; i <= end; i += 700) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
      yield data.sublist(i, (i + 700 > end + 1) ? end + 1 : i + 700);
    }
  }

  @override
  Future<void> close() async {}
}
