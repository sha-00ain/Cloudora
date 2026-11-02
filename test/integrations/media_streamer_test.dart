import 'dart:convert';
import 'dart:io';

import 'package:cloudora/integrations/telegram/tdlib_media_streamer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/index_harness.dart';

void main() {
  group('parseByteRange', () {
    test('forms', () {
      expect(parseByteRange(null, 100), isNull);
      expect(parseByteRange('bytes=0-', 100), (0, 99));
      expect(parseByteRange('bytes=10-19', 100), (10, 19));
      expect(parseByteRange('bytes=90-500', 100), (90, 99));
      expect(parseByteRange('bytes=-10', 100), (90, 99));
      expect(parseByteRange('garbage', 100), isNull);
      expect(parseByteRange('bytes=0-1,5-6', 100), isNull);
    });

    test('unsatisfiable ranges throw', () {
      expect(() => parseByteRange('bytes=100-', 100), throwsFormatException);
      expect(() => parseByteRange('bytes=-0', 100), throwsFormatException);
      expect(() => parseByteRange('bytes=20-10', 100), throwsFormatException);
    });
  });

  group('TdlibMediaStreamer', () {
    late Directory dir;
    late File data;
    late IndexHarness h;
    final calls = <String>[];

    setUp(() async {
      calls.clear();
      h = IndexHarness();
      dir = await Directory.systemTemp.createTemp('cloudora_stream');
      data = File('${dir.path}/v.bin')
        ..writeAsBytesSync(List.generate(1000, (i) => i % 251));
    });
    tearDown(() async {
      h.dispose();
      await dir.delete(recursive: true);
    });

    Future<Map<String, dynamic>> fakeTd(
      Map<String, dynamic> r, {
      Duration? timeout,
    }) async {
      calls.add(r['@type'] as String);
      switch (r['@type']) {
        case 'getMessage':
          return {
            'content': {
              '@type': 'messageDocument',
              'document': {
                'mime_type': 'video/mp4',
                'document': {'id': 7, 'size': 1000},
              },
            },
          };
        case 'getFile':
          return {
            'local': {
              'path': data.path,
              'is_downloading_completed': true,
              'download_offset': 0,
              'downloaded_prefix_size': 1000,
            },
          };
        default:
          return {'@type': 'ok'};
      }
    }

    test('serves ranges from the cached file and cleans up on close', () async {
      final file = await h.addFile('v.mp4', message: 5);
      final stream = await TdlibMediaStreamer(fakeTd).open(file);
      final client = HttpClient();
      try {
        final req = await client.getUrl(Uri.parse(stream.url));
        req.headers.set(HttpHeaders.rangeHeader, 'bytes=10-19');
        final res = await req.close();
        expect(res.statusCode, 206);
        expect(
          res.headers.value(HttpHeaders.contentRangeHeader),
          'bytes 10-19/1000',
        );
        final body = await res.fold<List<int>>([], (a, b) => a..addAll(b));
        expect(body, data.readAsBytesSync().sublist(10, 20));

        final all = await (await client.getUrl(Uri.parse(stream.url))).close();
        expect(all.statusCode, 200);
        expect((await all.fold<int>(0, (a, b) => a + b.length)), 1000);

        final bad = await client.getUrl(Uri.parse('${stream.url}x'));
        expect((await bad.close()).statusCode, 404);
      } finally {
        client.close(force: true);
        await stream.close();
      }
      expect(
        calls,
        containsAll(['getMessage', 'cancelDownloadFile', 'deleteFile']),
      );
      expect(utf8.encode(stream.url), isNotEmpty);
    });

    test('a message without a document is refused', () async {
      final file = await h.addFile('v.mp4', message: 5);
      Future<Map<String, dynamic>> none(
        Map<String, dynamic> r, {
        Duration? timeout,
      }) async => {
        'content': {'@type': 'messageText'},
      };
      expect(TdlibMediaStreamer(none).open(file), throwsStateError);
    });
  });
}
