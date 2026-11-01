import '../../domain/index/file_categories.dart';
import '../../domain/index/file_query.dart';
import '../../l10n/app_localizations.dart';

String collectionLabel(AppLocalizations l, SmartCollection c) => switch (c) {
  SmartCollection.starred => l.collStarred,
  SmartCollection.recent => l.collRecent,
  SmartCollection.images => l.collImages,
  SmartCollection.documents => l.collDocuments,
  SmartCollection.videos => l.collVideos,
  SmartCollection.audio => l.collAudio,
  SmartCollection.archives => l.collArchives,
  SmartCollection.large => l.collLarge,
  SmartCollection.downloads => l.collDownloads,
  SmartCollection.missing => l.collMissing,
  SmartCollection.trash => l.collTrash,
};

String categoryLabel(AppLocalizations l, FileCategory c) => switch (c) {
  FileCategory.image => l.catImage,
  FileCategory.video => l.catVideo,
  FileCategory.audio => l.catAudio,
  FileCategory.document => l.catDocument,
  FileCategory.archive => l.catArchive,
  FileCategory.other => l.catOther,
};

String sortLabel(AppLocalizations l, FileSort s) => switch (s) {
  FileSort.name => l.sortName,
  FileSort.size => l.sortSize,
  FileSort.added => l.sortAdded,
  FileSort.type => l.sortType,
  FileSort.recent => l.sortRecent,
};
