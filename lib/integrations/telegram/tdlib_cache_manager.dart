import '../../domain/cache/cache_manager.dart';
import 'td_transport.dart';

/// [CacheManager] over TDLib.
///
/// * `getStorageStatisticsFast` -> `storageStatisticsFast{files_size,
///   file_count, ...}`.
/// * `optimizeStorage(size, ttl, count, immunity_delay, file_types, chat_ids,
///   exclude_chat_ids, return_deleted_file_statistics, chat_limit)`; the
///   default `immunity_delay` (-1) protects files created in the last hour, so
///   transfers in flight are not disturbed. Restricted to the storage chat.
class TdlibCacheManager implements CacheManager {
  TdlibCacheManager(this._request, this._storageChatId);

  final TdRequest _request;
  final Future<int?> Function() _storageChatId;

  @override
  Future<CacheStats> stats() async {
    final r = await _request(<String, dynamic>{
      '@type': 'getStorageStatisticsFast',
    });
    return CacheStats(
      bytes: (r['files_size'] as num?)?.toInt() ?? 0,
      fileCount: (r['file_count'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<CacheStats> clear() async {
    final chat = await _storageChatId();
    // Never widen the scope to every chat when the storage chat is unknown.
    if (chat == null) return const CacheStats(bytes: 0, fileCount: 0);
    final r = await _request(<String, dynamic>{
      '@type': 'optimizeStorage',
      'size': 0,
      'ttl': 0,
      'count': 0,
      'immunity_delay': -1,
      'file_types': <Object>[],
      'chat_ids': <int>[chat],
      'exclude_chat_ids': <int>[],
      'return_deleted_file_statistics': true,
      'chat_limit': 0,
    });
    return CacheStats(
      bytes: (r['size'] as num?)?.toInt() ?? 0,
      fileCount: (r['count'] as num?)?.toInt() ?? 0,
    );
  }
}
