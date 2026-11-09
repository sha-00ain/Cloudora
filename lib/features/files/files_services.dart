import '../../domain/cache/cache_manager.dart';
import '../../domain/connectivity/connection_monitor.dart';
import '../../domain/index/index_reconciler.dart';
import '../../domain/index/index_repositories.dart';
import '../../domain/index/index_snapshot.dart';
import '../../domain/index/trash_service.dart';
import '../../domain/preview/file_preview_service.dart';
import '../../domain/preview/thumbnail_service.dart';
import '../../domain/sharing/share_service.dart';
import '../../domain/transfers/transfer_manager.dart';

/// Everything the Files screen needs, built once per signed-in session.
class FilesServices {
  FilesServices({
    required this.folders,
    required this.files,
    required this.remote,
    required this.reconciler,
    required this.snapshots,
    required this.tags,
    required this.connection,
    required this.cache,
    required this.trash,
    required this.previews,
    required this.transfers,
    required this.downloadDirectory,
    required Future<void> Function() onDispose,
    this.indexRecovered = false,
    this.thumbnails,
    this.sharing,
  }) : _onDispose = onDispose;

  final FolderRepository folders;
  final FileRepository files;
  final RemoteStorage remote;
  final IndexReconciler reconciler;
  final IndexSnapshotService snapshots;

  /// The local index was damaged or belonged to another account and has been
  /// reset; it is rebuilt from Telegram (stars and tags are lost).
  final bool indexRecovered;
  final TagRepository tags;
  final ConnectionMonitor connection;
  final CacheManager cache;
  final TrashService trash;
  final FilePreviewService previews;

  /// Optional: list/grid thumbnails.
  final ThumbnailService? thumbnails;

  /// Optional: send files and folders to other Telegram chats.
  final ShareService? sharing;
  final TransferManager transfers;

  /// Where downloaded files are written.
  final Future<String> Function() downloadDirectory;
  final Future<void> Function() _onDispose;

  Future<void> dispose() async {
    await transfers.dispose();
    await _onDispose();
  }
}

/// Creates [FilesServices] once the user is signed in.
typedef FilesServicesFactory = Future<FilesServices> Function();
