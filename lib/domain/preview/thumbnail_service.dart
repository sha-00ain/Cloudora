import '../index/index_models.dart';

/// Small preview pictures for the file list and grid (like Google Drive).
abstract interface class ThumbnailService {
  /// Local path of a thumbnail image, or `null` when Telegram has none or it
  /// could not be fetched. Never throws.
  Future<String?> pathFor(FileRecord file);
}
