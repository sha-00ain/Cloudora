import 'dart:io';

import 'package:cloudora/data/io/url_fetcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parse and file names', () {
    test('only http and https links', () {
      expect(UrlFetcher.parse('https://a.com/x.pdf'), isNotNull);
      expect(UrlFetcher.parse('  http://a.com '), isNotNull);
      expect(UrlFetcher.parse('ftp://a.com/x'), isNull);
      expect(UrlFetcher.parse('file:///etc/passwd'), isNull);
      expect(UrlFetcher.parse('not a link'), isNull);
      expect(UrlFetcher.parse('https://'), isNull);
    });

    test('name from header, then path, then fallback', () {
      final u = Uri.parse('https://a.com/dir/file%20one.pdf?x=1');
      expect(UrlFetcher.fileNameFor(u, null), 'file one.pdf');
      expect(
        UrlFetcher.fileNameFor(u, 'attachment; filename="r.zip"'),
        'r.zip',
      );
      expect(
        UrlFetcher.fileNameFor(u, "attachment; filename*=UTF-8''a%20b.txt"),
        'a b.txt',
      );
      expect(
        UrlFetcher.fileNameFor(Uri.parse('https://a.com/'), null),
        'download',
      );
      expect(
        UrlFetcher.fileNameFor(u, 'attachment; filename="../../x.sh"'),
        '.._.._x.sh',
      );
    });
  });

  group('download', () {
    late HttpServer server;
    late Directory dir;
    late Uri base;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('url_fetch');
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      base = Uri.parse('http://127.0.0.1:${server.port}');
      server.listen((req) {
        final res = req.response;
        switch (req.uri.path) {
          case '/ok.bin':
            res.add(List.filled(5000, 7));
          case '/named':
            res.headers.set(
              'content-disposition',
              'attachment; filename="n.txt"',
            );
            res.write('hi');
          case '/big':
            res.add(List.filled(3000, 1));
          default:
            res.statusCode = 404;
        }
        res.close();
      });
    });
    tearDown(() async {
      await server.close(force: true);
      dir.deleteSync(recursive: true);
    });

    test('saves the bytes under the right name', () async {
      final path = await UrlFetcher().download(base.resolve('/ok.bin'), dir);
      expect(path, endsWith('/ok.bin'));
      expect(File(path).readAsBytesSync(), List.filled(5000, 7));
      final named = await UrlFetcher().download(base.resolve('/named'), dir);
      expect(named, endsWith('/n.txt'));
      expect(File(named).readAsStringSync(), 'hi');
    });

    test('an HTTP error is reported and leaves nothing', () async {
      await expectLater(
        UrlFetcher().download(base.resolve('/missing'), dir),
        throwsA(
          isA<UrlFetchException>().having((e) => e.status, 'status', 404),
        ),
      );
      expect(
        dir.listSync().expand((e) => e is Directory ? e.listSync() : [e]),
        isEmpty,
      );
    });

    test('a file over the limit is refused and removed', () async {
      await expectLater(
        UrlFetcher(maxBytes: 1000).download(base.resolve('/big'), dir),
        throwsA(
          isA<UrlFetchException>().having(
            (e) => e.failure,
            'failure',
            UrlFailure.tooLarge,
          ),
        ),
      );
      expect(
        dir.listSync().expand((e) => e is Directory ? e.listSync() : [e]),
        isEmpty,
      );
    });

    test('an unreachable server is a network failure', () async {
      await server.close(force: true);
      await expectLater(
        UrlFetcher().download(base.resolve('/ok.bin'), dir),
        throwsA(
          isA<UrlFetchException>().having(
            (e) => e.failure,
            'failure',
            UrlFailure.network,
          ),
        ),
      );
    });

    test('a non-http scheme is refused before any request', () async {
      await expectLater(
        UrlFetcher().download(Uri.parse('ftp://x/y'), dir),
        throwsA(
          isA<UrlFetchException>().having(
            (e) => e.failure,
            'failure',
            UrlFailure.badUrl,
          ),
        ),
      );
    });
  });
}
