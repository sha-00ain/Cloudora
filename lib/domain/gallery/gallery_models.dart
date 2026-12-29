import '../backup/backup_service.dart';

enum MediaKind { photo, video }

/// A photo or video file found on the device.
final class DeviceMedia {
  const DeviceMedia({
    required this.path,
    required this.kind,
    required this.size,
    required this.modified,
  });

  final String path;
  final MediaKind kind;
  final int size;

  /// Local time of the last change (a good stand-in for the capture date).
  final DateTime modified;

  String get name => BackupService.baseName(path);

  /// Name of the containing folder ("Camera", "Screenshots").
  String get folder {
    final parts = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
    final list = parts.toList();
    return list.length >= 2 ? list[list.length - 2] : '';
  }

  /// Same key the auto-backup ledger uses, so both agree on "backed up".
  String get backupKey => BackupService.keyFor(
    path: path,
    size: size,
    modifiedMillis: modified.millisecondsSinceEpoch,
  );
}

/// A day heading with its items (newest first).
final class GallerySection {
  const GallerySection(this.day, this.items);

  final DateTime day;
  final List<DeviceMedia> items;
}

/// A device folder shown as an album.
final class GalleryAlbum {
  const GalleryAlbum(this.name, this.items);

  final String name;
  final List<DeviceMedia> items;

  DeviceMedia get cover => items.first;
}

abstract final class GalleryLogic {
  static const photoExtensions = {
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'bmp',
    'heic',
    'heif',
  };
  static const videoExtensions = {
    'mp4',
    'mov',
    'mkv',
    'webm',
    '3gp',
    'avi',
    'm4v',
  };

  static MediaKind? kindOf(String path) {
    final dot = path.lastIndexOf('.');
    if (dot < 0) return null;
    final ext = path.substring(dot + 1).toLowerCase();
    if (photoExtensions.contains(ext)) return MediaKind.photo;
    if (videoExtensions.contains(ext)) return MediaKind.video;
    return null;
  }

  static DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

  /// Newest first, one section per calendar day.
  static List<GallerySection> groupByDay(List<DeviceMedia> items) {
    final sorted = [...items]..sort((a, b) => b.modified.compareTo(a.modified));
    final out = <GallerySection>[];
    for (final m in sorted) {
      final day = dayOf(m.modified);
      if (out.isNotEmpty && out.last.day == day) {
        out.last.items.add(m);
      } else {
        out.add(GallerySection(day, [m]));
      }
    }
    return out;
  }

  /// Albums are device folders; biggest first.
  static List<GalleryAlbum> albumsOf(List<DeviceMedia> items) {
    final byFolder = <String, List<DeviceMedia>>{};
    for (final m in items) {
      byFolder.putIfAbsent(m.folder, () => []).add(m);
    }
    final albums = [
      for (final e in byFolder.entries)
        GalleryAlbum(
          e.key,
          [...e.value]..sort((a, b) => b.modified.compareTo(a.modified)),
        ),
    ]..sort((a, b) => b.items.length.compareTo(a.items.length));
    return albums;
  }

  /// Items taken on today's month and day in an earlier year ("On this day").
  static List<DeviceMedia> onThisDay(List<DeviceMedia> items, DateTime now) => [
    for (final m in items)
      if (m.modified.month == now.month &&
          m.modified.day == now.day &&
          m.modified.year < now.year)
        m,
  ]..sort((a, b) => b.modified.compareTo(a.modified));

  /// Case-insensitive match on file name, folder or a date such as
  /// `2026-11` / `2026-11-07`.
  static bool matches(DeviceMedia m, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final d = m.modified;
    final date =
        '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    return m.name.toLowerCase().contains(q) ||
        m.folder.toLowerCase().contains(q) ||
        date.contains(q);
  }
}
