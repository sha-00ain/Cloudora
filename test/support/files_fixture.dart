import 'dart:async';

import 'package:cloudora/data/db/sqlite_tag_repository.dart';
import 'package:cloudora/data/db/sqlite_transfer_repository.dart';
import 'package:cloudora/domain/cache/cache_manager.dart';
import 'package:cloudora/domain/connectivity/connection_monitor.dart';
import 'package:cloudora/domain/index/folder_rules.dart';
import 'package:cloudora/domain/index/import_sources.dart';
import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/domain/index/index_reconciler.dart';
import 'package:cloudora/domain/index/integrity.dart';
import 'package:cloudora/domain/index/index_repositories.dart';
import 'package:cloudora/domain/index/index_snapshot.dart';
import 'package:cloudora/domain/index/trash_service.dart';
import 'package:cloudora/domain/preview/file_preview_service.dart';
import 'package:cloudora/domain/transfers/transfer_manager.dart';
import 'package:cloudora/features/files/file_picker_port.dart';
import 'package:cloudora/features/files/files_services.dart';

import 'import_fakes.dart';
import 'index_harness.dart';
import 'transfer_fakes.dart';

class FakeRemoteStorage implements RemoteStorage {
  int? chat;
  RemoteListing? listing;
  Object? listError;
  Object? createError;
  var createCalls = 0;
  var listCalls = 0;
  List<StorageChatCandidate> candidates = [];

  Object? chatError;

  @override
  Future<int?> storedChatId() async {
    if (chatError != null) throw chatError!;
    return chat;
  }

  @override
  Future<int> createStorageChat() async {
    createCalls++;
    if (createError != null) throw createError!;
    return chat = IndexHarness.chatId;
  }

  @override
  Future<List<StorageChatCandidate>> discoverCandidates() async => candidates;

  @override
  Future<void> adoptStorageChat(int chatId) async => chat = chatId;

  @override
  Future<RemoteListing> listAll({void Function(int found)? onProgress}) async {
    listCalls++;
    if (listError != null) throw listError!;
    return listing ??
        RemoteListing(
          chatId: chat ?? IndexHarness.chatId,
          files: const [],
          complete: true,
        );
  }
}

class FakeRemoteDeleter implements RemoteMessageDeleter {
  final calls = <(int, List<int>)>[];
  Object? error;

  @override
  Future<void> deleteMessages(int chatId, List<int> messageIds) async {
    calls.add((chatId, List.of(messageIds)));
    if (error != null) throw error!;
  }
}

class FakePreviewReader implements PreviewTextReader {
  String text = 'hello';

  @override
  Future<String> readText(String path, int maxBytes) async => text;
}

class FakeConnection implements ConnectionMonitor {
  var _current = ConnectionStatus.unknown;
  final _changes = StreamController<ConnectionStatus>.broadcast();

  @override
  ConnectionStatus get current => _current;

  @override
  Stream<ConnectionStatus> get changes => _changes.stream;

  void set(ConnectionStatus s) {
    _current = s;
    _changes.add(s);
  }
}

class FakeCache implements CacheManager {
  var bytes = 5000;
  var count = 3;
  var clearCalls = 0;
  Object? error;

  @override
  Future<CacheStats> stats() async {
    if (error != null) throw error!;
    return CacheStats(bytes: bytes, fileCount: count);
  }

  @override
  Future<CacheStats> clear() async {
    if (error != null) throw error!;
    clearCalls++;
    final freed = CacheStats(bytes: bytes, fileCount: count);
    bytes = 0;
    count = 0;
    return freed;
  }
}

class FakePicker implements FilePickerPort {
  List<String> next = [];
  var calls = 0;

  @override
  Future<List<String>> pickFiles() async {
    calls++;
    return next;
  }

  @override
  Future<String?> pickImage() async => next.isEmpty ? null : next.first;
}

/// A complete [FilesServices] over an in-memory database and fakes.
class FilesFixture {
  FilesFixture({int? chat = IndexHarness.chatId, bool indexRecovered = false}) {
    remote.chat = chat;
    services = FilesServices(
      folders: h.folders,
      files: h.files,
      indexRecovered: indexRecovered,
      remote: remote,
      reconciler: IndexReconciler(folders: h.folders, files: h.files),
      snapshots: IndexSnapshotService(folders: h.folders, files: h.files),
      tags: SqliteTagRepository(h.db, ids: h.nextId, clock: h.nextTime),
      connection: connection,
      cache: cache,
      trash: TrashService(files: h.files, remote: deleter, chunkSize: 2),
      notes: FileNotes(h.db),
      meta: h.db,
      rules: FolderRules(meta: h.db, files: h.files, folders: h.folders),
      imports: ImportService(
        meta: h.db,
        chats: importChats,
        reconciler: IndexReconciler(folders: h.folders, files: h.files),
        files: h.files,
        storageChatId: remote.storedChatId,
      ),
      previews: FilePreviewService(
        backend: backend,
        files: h.files,
        reader: previewReader,
      ),
      transfers: TransferManager(
        transfers: SqliteTransferRepository(
          h.db,
          ids: h.nextId,
          clock: h.nextTime,
        ),
        files: h.files,
        folders: h.folders,
        backend: backend,
        fileSystem: fs,
        storageChatId: remote.storedChatId,
        progressInterval: Duration.zero,
        delay: (_) async {},
      ),
      downloadDirectory: () async => '/downloads',
      onDispose: () async {},
    );
  }

  final h = IndexHarness();
  final importChats = FakeChatFiles();
  final remote = FakeRemoteStorage();
  final backend = FakeTransferBackend();
  final fs = MemoryFileSystem();
  final picker = FakePicker();
  final deleter = FakeRemoteDeleter();
  final connection = FakeConnection();
  final cache = FakeCache();
  final previewReader = FakePreviewReader();
  late final FilesServices services;

  Future<void> dispose() async {
    await services.transfers.dispose();
    h.dispose();
  }
}
