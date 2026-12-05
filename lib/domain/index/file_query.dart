import 'file_categories.dart';
import 'index_models.dart';

enum FileSort { name, size, added, type, recent }

enum TrashScope { exclude, only, include }

/// A search/filter/sort request over the file index.
final class FileQuery {
  const FileQuery({
    this.folderId,
    this.anyFolder = false,
    this.text = '',
    this.category,
    this.starredOnly = false,
    this.tagId,
    this.state,
    this.trash = TrashScope.exclude,
    this.addedSince,
    this.recentSince,
    this.minSize,
    this.downloadedOnly = false,
    this.sort = FileSort.name,
    this.descending = false,
    this.limit = 1000,
    this.offset = 0,
  });

  /// Folder to list when [anyFolder] is false (`null` = root).
  final String? folderId;

  /// Ignore the folder: search the whole index.
  final bool anyFolder;

  /// Matches file names and tag names (case-insensitive, literal text).
  final String text;
  final FileCategory? category;
  final bool starredOnly;
  final String? tagId;
  final FileState? state;
  final TrashScope trash;
  final DateTime? addedSince;

  /// Added or opened since this time (the Recent collection).
  final DateTime? recentSince;
  final int? minSize;

  /// Only files that have a finished download.
  final bool downloadedOnly;
  final FileSort sort;
  final bool descending;
  final int limit;
  final int offset;

  FileQuery copyWith({
    String? folderId,
    bool? anyFolder,
    String? text,
    FileCategory? category,
    bool clearCategory = false,
    bool? starredOnly,
    String? tagId,
    bool clearTag = false,
    FileSort? sort,
    bool? descending,
    int? limit,
    int? offset,
  }) => FileQuery(
    folderId: folderId ?? this.folderId,
    anyFolder: anyFolder ?? this.anyFolder,
    text: text ?? this.text,
    category: clearCategory ? null : (category ?? this.category),
    starredOnly: starredOnly ?? this.starredOnly,
    tagId: clearTag ? null : (tagId ?? this.tagId),
    state: state,
    trash: trash,
    addedSince: addedSince,
    recentSince: recentSince,
    minSize: minSize,
    downloadedOnly: downloadedOnly,
    sort: sort ?? this.sort,
    descending: descending ?? this.descending,
    limit: limit ?? this.limit,
    offset: offset ?? this.offset,
  );
}

/// Built-in smart collections: ready-made queries over the whole index.
enum SmartCollection {
  starred,
  recent,
  images,
  documents,
  videos,
  audio,
  archives,
  large,
  downloads,
  missing,
  trash;

  /// Size above which a file counts as "large" (100 MiB).
  static const int largeBytes = 100 * 1024 * 1024;

  /// How far back "Recent" looks.
  static const Duration recentWindow = Duration(days: 30);

  FileQuery toQuery(DateTime now, {String text = ''}) {
    switch (this) {
      case starred:
        return FileQuery(anyFolder: true, starredOnly: true, text: text);
      case recent:
        return FileQuery(
          anyFolder: true,
          recentSince: now.subtract(recentWindow),
          sort: FileSort.recent,
          descending: true,
          text: text,
        );
      case images:
        return FileQuery(
          anyFolder: true,
          category: FileCategory.image,
          text: text,
        );
      case documents:
        return FileQuery(
          anyFolder: true,
          category: FileCategory.document,
          text: text,
        );
      case videos:
        return FileQuery(
          anyFolder: true,
          category: FileCategory.video,
          text: text,
        );
      case audio:
        return FileQuery(
          anyFolder: true,
          category: FileCategory.audio,
          text: text,
        );
      case archives:
        return FileQuery(
          anyFolder: true,
          category: FileCategory.archive,
          text: text,
        );
      case large:
        return FileQuery(
          anyFolder: true,
          minSize: largeBytes,
          sort: FileSort.size,
          descending: true,
          text: text,
        );
      case downloads:
        return FileQuery(
          anyFolder: true,
          downloadedOnly: true,
          sort: FileSort.recent,
          descending: true,
          text: text,
        );
      case missing:
        return FileQuery(
          anyFolder: true,
          state: FileState.missing,
          text: text,
        );
      case trash:
        return FileQuery(
          anyFolder: true,
          trash: TrashScope.only,
          sort: FileSort.recent,
          descending: true,
          text: text,
        );
    }
  }
}
