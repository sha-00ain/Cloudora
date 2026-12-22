import 'dart:convert';
import 'dart:io';

import '../../domain/gallery/gallery_models.dart';
import '../../domain/gallery/media_scanner.dart';

/// Where photos and videos usually live. Android: DCIM, Pictures, Movies.
/// Windows: Pictures and Videos in the user's profile.
List<String> defaultMediaRoots() {
  if (Platform.isAndroid) {
    return const [
      '/storage/emulated/0/DCIM',
      '/storage/emulated/0/Pictures',
      '/storage/emulated/0/Movies',
    ];
  }
  final home =
      Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
  if (home == null || home.isEmpty) return const [];
  final sep = Platform.pathSeparator;
  return ['$home${sep}Pictures', '$home${sep}Videos'];
}

/// Reads the folders with `dart:io`. It only reads; it never changes or
/// deletes a file.
class IoMediaScanner implements MediaScanner {
  IoMediaScanner(this.roots, {this.maxItems = 20000});

  @override
  final List<String> roots;
  final int maxItems;

  @override
  Future<List<DeviceMedia>> scan() async {
    final out = <DeviceMedia>[];
    final seen = <String>{};
    for (final root in roots) {
      final dir = Directory(root);
      try {
        if (!await dir.exists()) continue;
        await for (final e in dir.list(recursive: true, followLinks: false)) {
          if (e is! File) continue;
          final rel = e.path.substring(dir.path.length);
          final parts = rel.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
          // Hidden folders (.thumbnails) and Android's trash (.trashed-…).
          if (parts.any((p) => p.startsWith('.'))) continue;
          final kind = GalleryLogic.kindOf(e.path);
          if (kind == null || !seen.add(e.path)) continue;
          final FileStat stat;
          try {
            stat = await e.stat();
          } on FileSystemException {
            continue;
          }
          if (stat.size == 0) continue;
          out.add(
            DeviceMedia(
              path: e.path,
              kind: kind,
              size: stat.size,
              modified: stat.modified,
            ),
          );
          if (out.length >= maxItems) return out;
        }
      } on FileSystemException {
        // A folder we may not read (no permission yet): skip it.
      }
    }
    return out;
  }
}

/// Favourites in a one-key-per-line file.
class FileGalleryPrefs implements GalleryPrefs {
  FileGalleryPrefs(this.directory);

  final Directory directory;

  File get _file => File('${directory.path}/gallery_favorites.json');

  @override
  Future<Set<String>> loadFavorites() async {
    try {
      if (!await _file.exists()) return <String>{};
      final j = jsonDecode(await _file.readAsString());
      return j is List ? j.whereType<String>().toSet() : <String>{};
    } on Object {
      return <String>{};
    }
  }

  @override
  Future<void> saveFavorites(Set<String> keys) async {
    await directory.create(recursive: true);
    await _file.writeAsString(jsonEncode(keys.toList()), flush: true);
  }
}
