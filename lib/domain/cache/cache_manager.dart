/// Size of what Telegram's client keeps on disk for Cloudora.
final class CacheStats {
  const CacheStats({required this.bytes, required this.fileCount});
  final int bytes;
  final int fileCount;
}

/// Telegram client cache (downloaded copies kept for speed). Clearing it never
/// touches the user's own files or anything stored in Telegram.
abstract interface class CacheManager {
  Future<CacheStats> stats();

  /// Deletes cached files and returns how much was freed.
  Future<CacheStats> clear();
}
