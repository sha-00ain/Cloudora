import 'package:cloudora/integrations/telegram/tdlib_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('stats reads getStorageStatisticsFast', () async {
    final sent = <Map<String, dynamic>>[];
    final m = TdlibCacheManager((r) async {
      sent.add(r);
      return <String, dynamic>{
        '@type': 'storageStatisticsFast',
        'files_size': 12345,
        'file_count': 7,
      };
    }, () async => -1001);
    final s = await m.stats();
    expect(s.bytes, 12345);
    expect(s.fileCount, 7);
    expect(sent.single['@type'], 'getStorageStatisticsFast');
  });

  test(
    'clear optimizes only the storage chat and reports what was freed',
    () async {
      late Map<String, dynamic> sent;
      final m = TdlibCacheManager((r) async {
        sent = r;
        return <String, dynamic>{
          '@type': 'storageStatistics',
          'size': 900,
          'count': 2,
        };
      }, () async => -1001);
      final freed = await m.clear();
      expect(freed.bytes, 900);
      expect(freed.fileCount, 2);
      expect(sent['@type'], 'optimizeStorage');
      expect(sent['chat_ids'], [-1001]);
      expect(sent['size'], 0);
      expect(sent['count'], 0);
      expect(sent['ttl'], 0);
      expect(sent['immunity_delay'], -1);
      expect(sent['return_deleted_file_statistics'], isTrue);
    },
  );

  test('clear never runs without a known storage chat', () async {
    var calls = 0;
    final m = TdlibCacheManager((r) async {
      calls++;
      return <String, dynamic>{};
    }, () async => null);
    final freed = await m.clear();
    expect(freed.bytes, 0);
    expect(calls, 0);
  });
}
