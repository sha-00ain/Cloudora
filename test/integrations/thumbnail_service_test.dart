import 'package:cloudora/integrations/telegram/tdlib_thumbnail_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/index_harness.dart';

void main() {
  late IndexHarness h;
  setUp(() => h = IndexHarness());
  tearDown(() => h.dispose());

  Map<String, dynamic> message({bool withThumb = true}) => {
    'content': {
      '@type': 'messageDocument',
      'document': {
        if (withThumb)
          'thumbnail': {
            'file': {'id': 5},
          },
        'document': {'id': 1},
      },
    },
  };

  test('downloads the thumbnail once per file and remembers it', () async {
    final calls = <String>[];
    Future<Map<String, dynamic>> td(
      Map<String, dynamic> r, {
      Duration? timeout,
    }) async {
      calls.add(r['@type'] as String);
      if (r['@type'] == 'getMessage') return message();
      expect(r['file_id'], 5, reason: 'the thumbnail, never the file itself');
      return {
        'local': {'path': '/cache/t.jpg', 'is_downloading_completed': true},
      };
    }

    final svc = TdlibThumbnailService(td);
    final f = await h.addFile('a.png', message: 3);
    expect(await svc.pathFor(f), '/cache/t.jpg');
    expect(await svc.pathFor(f), '/cache/t.jpg');
    expect(calls, ['getMessage', 'downloadFile']);
  });

  test(
    'no thumbnail or a failure gives null, and failures can be retried',
    () async {
      var fail = true;
      Future<Map<String, dynamic>> td(
        Map<String, dynamic> r, {
        Duration? timeout,
      }) async {
        if (fail) throw StateError('offline');
        return message(withThumb: false);
      }

      final svc = TdlibThumbnailService(td);
      final f = await h.addFile('a.png', message: 3);
      expect(await svc.pathFor(f), isNull);
      fail = false;
      expect(await svc.pathFor(f), isNull); // retried: now "no thumbnail"
    },
  );

  test('at most maxParallel requests run at once', () async {
    var running = 0;
    var peak = 0;
    Future<Map<String, dynamic>> td(
      Map<String, dynamic> r, {
      Duration? timeout,
    }) async {
      running++;
      peak = running > peak ? running : peak;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      running--;
      return message(withThumb: false);
    }

    final svc = TdlibThumbnailService(td, maxParallel: 2);
    final files = [
      for (var i = 0; i < 6; i++) await h.addFile('f$i.png', message: 100 + i),
    ];
    await Future.wait(files.map(svc.pathFor));
    expect(peak, lessThanOrEqualTo(2));
  });
}
