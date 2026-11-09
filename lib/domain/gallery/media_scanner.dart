import 'gallery_models.dart';

/// Finds the photos and videos on this device.
abstract interface class MediaScanner {
  /// Folders that are looked through.
  List<String> get roots;

  Future<List<DeviceMedia>> scan();
}

/// Remembers which items the user marked as favourite (by backup key).
abstract interface class GalleryPrefs {
  Future<Set<String>> loadFavorites();
  Future<void> saveFavorites(Set<String> keys);
}
