import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/db/cloudora_database.dart';
import '../data/io/account_paths.dart';
import '../data/db/account_binding.dart';
import '../data/db/sqlite_file_repository.dart';
import '../data/db/sqlite_folder_repository.dart';
import '../data/db/sqlite_tag_repository.dart';
import '../data/io/io_preview_reader.dart';
import '../domain/index/trash_service.dart';
import '../domain/preview/file_preview_service.dart';
import '../integrations/telegram/tdlib_cache_manager.dart';
import '../integrations/telegram/tdlib_connection_monitor.dart';
import '../integrations/telegram/tdlib_media_streamer.dart';
import '../integrations/telegram/tdlib_thumbnail_service.dart';
import '../integrations/telegram/tdlib_remote_deleter.dart';
import '../integrations/telegram/tdlib_share_gateway.dart';
import '../data/db/sqlite_transfer_repository.dart';
import '../data/io/io_local_file_system.dart';
import '../domain/index/index_reconciler.dart';
import '../domain/index/index_snapshot.dart';
import '../domain/sharing/share_service.dart';
import '../domain/transfers/transfer_manager.dart';
import '../data/io/file_backup_store.dart';
import '../domain/backup/backup_models.dart';
import '../domain/chat/chat_gateway.dart';
import '../features/files/files_services.dart';
import '../integrations/telegram/tdlib_chat_gateway.dart';
import '../features/settings/settings_store.dart';
import '../integrations/telegram/tdlib_remote_index_source.dart';
import '../integrations/telegram/tdlib_transfer_backend.dart';
import '../integrations/telegram/session_key_store.dart';
import '../integrations/telegram/td_config.dart';
import '../integrations/telegram/td_ffi_transport.dart';
import '../integrations/telegram/tdlib_auth_gateway.dart';
import 'app_config.dart';

/// Folders of one account (see [AccountPaths]).
Future<AccountPaths> accountPaths(String accountId) async {
  final support = await getApplicationSupportDirectory();
  return AccountPaths.forAccount(support.path, accountId);
}

/// Removes everything a discarded account stored. The `main` account's data
/// is only removed by signing out, never here.
Future<void> wipeAccountData(String accountId) async {
  if (accountId == 'main') return;
  final paths = await accountPaths(accountId);
  final dir = Directory(paths.baseDir);
  if (await dir.exists()) await dir.delete(recursive: true);
  // Its encryption key goes with it.
  try {
    await SessionKeyStore(PlatformSecretStore(), accountId: accountId).deleteAll();
  } on Object {
    // A leftover key protects nothing once the files are gone.
  }
}

/// The file that lists the accounts.
Future<String> accountsFilePath() async {
  final support = await getApplicationSupportDirectory();
  return p.join(support.path, 'accounts.json');
}

/// Opens (creating if needed) the local file index database in the per-user
/// application-support directory. Removed together with the TDLib data when
/// the user signs out.
Future<({CloudoraDatabase db, bool recovered})> openIndexDatabase(
  AccountPaths paths,
) async {
  final dir = Directory(paths.indexDir);
  await dir.create(recursive: true);
  return CloudoraDatabase.openRecovering(p.join(dir.path, 'cloudora_index.db'));
}

/// Auto-backup settings and history. They live inside the index folder, so
/// signing out removes them together with the rest of the account's data.
<<<<<<< HEAD
Future<BackupStore> createBackupStore() async {
  final support = await getApplicationSupportDirectory();
  return FileBackupStore(
    Directory(p.join(support.path, _indexDirName, 'backup')),
  );
}
=======
Future<BackupStore> createBackupStore(AccountPaths paths) async =>
    FileBackupStore(Directory(paths.backupDir));
>>>>>>> 516867a (Phases 14-20)

/// The chat client (full edition). It only needs the id of the Cloudora
/// storage channel, to keep that channel out of the chat list; it reads the
/// id from the index without writing anything.
ChatGateway createChatGateway(TdlibAuthGateway gateway, AccountPaths paths) {
  CloudoraDatabase? db;
  Future<int?> storageChatId() async {
    try {
      db ??= (await openIndexDatabase(paths)).db;
      final raw = await db!.read(TdlibRemoteIndexSource.storageChatKey);
      return raw == null ? null : int.tryParse(raw);
    } on Object {
      return null;
    }
  }

  return TdlibChatGateway(
    request: gateway.request,
    updates: gateway.tdUpdates,
    storageChatId: storageChatId,
    initialFolders: gateway.chatFoldersSnapshot,
  );
}

/// Wires the production Telegram gateway. TDLib data lives under the
/// per-user application-support directory (never in the cache or a shared
/// folder).
Future<TdlibAuthGateway> createTelegramGateway(
  AccountPaths paths, {
  String accountId = 'main',
}) async {
  final root = paths.tdlibRoot;
  final indexDir = paths.indexDir;

  final config = TdConfig(
    apiId: AppConfig.telegramApiId,
    apiHash: AppConfig.telegramApiHash,
    databaseDirectory: p.join(root, 'db'),
    filesDirectory: p.join(root, 'files'),
    languageCode: 'en',
    deviceModel: 'Cloudora (${Platform.operatingSystem})',
    systemVersion: Platform.operatingSystem,
    applicationVersion: AppConfig.appVersion,
  );

  return TdlibAuthGateway(
    transportFactory: () => TdFfiTransport.start(),
    keyStore: SessionKeyStore(PlatformSecretStore(), accountId: accountId),
    config: config,
    deleteLocalData: () async {
      final dir = Directory(root);
      if (await dir.exists()) await dir.delete(recursive: true);
      // The file index belongs to this Telegram account: remove it too, or a
      // different account signing in later would inherit stale records.
      try {
        final index = Directory(indexDir);
        if (await index.exists()) await index.delete(recursive: true);
      } on FileSystemException {
        // Best effort: a locked file must not stop the session wipe above.
      }
    },
  );
}

/// Builds the file index, remote storage access and transfer manager on top of
/// the signed-in Telegram client.
Future<FilesServices> createFilesServices(
  TdlibAuthGateway gateway,
  AccountPaths paths,
) async {
  final opened = await openIndexDatabase(paths);
  final db = opened.db;
  // A different account must never inherit another account's index.
  final accountChanged = await bindIndexToAccount(db, gateway.request);
  final folders = SqliteFolderRepository(db);
  final files = SqliteFileRepository(db);
  final remote = TdlibRemoteIndexSource(request: gateway.request, meta: db);
  final backend = TdlibTransferBackend(
    request: gateway.request,
    updates: gateway.tdUpdates,
  );
  final tags = SqliteTagRepository(db);
  final connection = TdlibConnectionMonitor(gateway.tdUpdates);
  final manager = TransferManager(
    transfers: SqliteTransferRepository(db),
    files: files,
    folders: folders,
    backend: backend,
    fileSystem: const IoLocalFileSystem(),
    storageChatId: remote.storedChatId,
  );
  return FilesServices(
    folders: folders,
    files: files,
    remote: remote,
    reconciler: IndexReconciler(folders: folders, files: files),
    snapshots: IndexSnapshotService(folders: folders, files: files),
    indexRecovered: opened.recovered || accountChanged,
    tags: tags,
    connection: connection,
    cache: TdlibCacheManager(gateway.request, remote.storedChatId),
    trash: TrashService(
      files: files,
      remote: TdlibRemoteDeleter(gateway.request),
    ),
    previews: FilePreviewService(
      backend: backend,
      files: files,
      reader: const IoPreviewTextReader(),
      streamer: TdlibMediaStreamer(gateway.request),
    ),
    thumbnails: TdlibThumbnailService(gateway.request),
    sharing: ShareService(
      files: files,
      folders: folders,
      gateway: TdlibShareGateway(gateway.request, remote.storedChatId),
    ),
    transfers: manager,
    downloadDirectory: _downloadDirectory,
    onDispose: () async {
      await connection.dispose();
      db.close();
    },
  );
}

/// Windows: the user's Downloads folder. Android: the app's own external
/// folder (no storage permission needed; reachable from a file manager on
/// older Android versions). Always inside a `Cloudora` sub-folder.
Future<String> _downloadDirectory() async {
  Directory? base;
  if (Platform.isWindows) {
    base = await getDownloadsDirectory();
  } else if (Platform.isAndroid) {
    final external = await getExternalStorageDirectory();
    if (external != null) base = Directory(p.join(external.path, 'Downloads'));
  }
  base ??= await getApplicationDocumentsDirectory();
  final dir = Directory(p.join(base.path, 'Cloudora'));
  await dir.create(recursive: true);
  return dir.path;
}

/// Where the theme/language choice is saved.
Future<FileSettingsStore> createSettingsStore() async {
  final support = await getApplicationSupportDirectory();
  return FileSettingsStore(p.join(support.path, 'settings.json'));
}
