import 'dart:async';

import 'package:cloudora/data/db/sqlite_transfer_repository.dart';
import 'package:cloudora/domain/index/caption_codec.dart';
import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/domain/transfers/transfer_manager.dart';
import 'package:cloudora/data/io/network_watcher.dart';
import 'package:cloudora/domain/transfers/transfer_models.dart';
import 'package:cloudora/domain/transfers/wifi_guard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../support/index_harness.dart';
import '../support/transfer_fakes.dart';

const _chat = IndexHarness.chatId;

RemoteFile _sent(int message, {String name = 'a.bin', int size = 100}) =>
    remoteFile(message, name: name, size: size);

void main() {
  late IndexHarness h;
  late SqliteTransferRepository repo;
  late FakeTransferBackend backend;
  late MemoryFileSystem fs;
  late TransferManager manager;
  int? storageChat;
  final delays = <Duration>[];

  TransferManager build({int maxConcurrent = 2, int maxAutoRetries = 2}) =>
      TransferManager(
        transfers: repo,
        files: h.files,
        folders: h.folders,
        backend: backend,
        fileSystem: fs,
        storageChatId: () async => storageChat,
        maxConcurrent: maxConcurrent,
        maxAutoRetries: maxAutoRetries,
        progressInterval: Duration.zero,
        delay: (d) async => delays.add(d),
      );

  setUp(() {
    h = IndexHarness();
    repo = SqliteTransferRepository(h.db, ids: h.nextId, clock: h.nextTime);
    backend = FakeTransferBackend();
    fs = MemoryFileSystem();
    storageChat = _chat;
    delays.clear();
    manager = build();
  });
  tearDown(() async {
    await manager.dispose();
    h.dispose();
  });

  Future<Transfer> state(String id) async => (await repo.get(id))!;
  Future<void> reach(String id, TransferState s) =>
      eventually(() async => (await state(id)).state == s);

  group('uploads', () {
    test('success: streamed upload becomes an indexed file', () async {
      fs.files['/in/photo.jpg'] = 5000;
      final t = await manager.enqueueUpload('/in/photo.jpg');
      await backend.waitForUploads(1);

      expect(backend.uploadRequests.single.chatId, _chat);
      expect(backend.uploadRequests.single.path, '/in/photo.jpg');
      expect(decodeCaption(backend.uploadRequests.single.caption), <String>[]);
      await reach(t.id, TransferState.running);

      backend.uploads.single.emit(2500, 5000);
      await eventually(() async => (await state(t.id)).doneBytes == 2500);

      backend.uploads.single.succeed(_sent(10, name: 'photo.jpg', size: 5000));
      await reach(t.id, TransferState.succeeded);

      final done = await state(t.id);
      expect(done.doneBytes, 5000);
      final file = (await h.files.get(done.fileId!))!;
      expect(file.name, 'photo.jpg');
      expect(file.remote, const RemoteKey(_chat, 10));
      expect(file.folderId, isNull);
    });

    test(
      'goes into the chosen folder and records the folder in the caption',
      () async {
        final d = await h.folders.ensurePath(['Work', '2026']);
        fs.files['/in/a.pdf'] = 10;
        final t = await manager.enqueueUpload('/in/a.pdf', folderId: d);
        await backend.waitForUploads(1);
        expect(decodeCaption(backend.uploadRequests.single.caption), [
          'Work',
          '2026',
        ]);
        backend.uploads.single.succeed(_sent(11, name: 'a.pdf'));
        await reach(t.id, TransferState.succeeded);
        expect((await h.files.list(d)).single.name, 'a.pdf');
      },
    );

    test(
      'name clash in the folder gets a suffix; nothing is overwritten',
      () async {
        await h.addFile('a.bin', message: 1);
        fs.files['/in/a.bin'] = 10;
        final t = await manager.enqueueUpload('/in/a.bin');
        await backend.waitForUploads(1);
        backend.uploads.single.succeed(_sent(2));
        await reach(t.id, TransferState.succeeded);
        final names = (await h.files.list(null)).map((f) => f.name).toList();
        expect(names, ['a (2).bin', 'a.bin']);
      },
    );

    test('a message already indexed is reused, not duplicated', () async {
      fs.files['/in/a.bin'] = 10;
      final t = await manager.enqueueUpload('/in/a.bin');
      await backend.waitForUploads(1);
      final existing = await h.addFile('from-refresh.bin', message: 77);
      backend.uploads.single.succeed(_sent(77));
      await reach(t.id, TransferState.succeeded);
      expect((await state(t.id)).fileId, existing.id);
      expect(await h.files.all(), hasLength(1));
    });

    test('target folder deleted mid-upload falls back to the root', () async {
      final d = await h.folders.create(name: 'gone');
      fs.files['/in/a.bin'] = 10;
      final t = await manager.enqueueUpload('/in/a.bin', folderId: d.id);
      await backend.waitForUploads(1);
      await h.folders.remove(d.id, mode: FolderRemoval.moveContentsUp);
      backend.uploads.single.succeed(_sent(5));
      await reach(t.id, TransferState.succeeded);
      expect((await h.files.list(null)).single.name, 'a.bin');
    });

    test('rejected before queuing', () async {
      await expectLater(
        manager.enqueueUpload('/in/missing.bin'),
        throwsA(
          isA<TransferRejected>().having(
            (e) => e.reason,
            'reason',
            TransferRejection.sourceMissing,
          ),
        ),
      );
      fs.files['/in/empty.bin'] = 0;
      await expectLater(
        manager.enqueueUpload('/in/empty.bin'),
        throwsA(
          isA<TransferRejected>().having(
            (e) => e.reason,
            'reason',
            TransferRejection.sourceEmpty,
          ),
        ),
      );
      fs.files['/in/ok.bin'] = 1;
      await expectLater(
        manager.enqueueUpload('/in/ok.bin', folderId: 'nope'),
        throwsA(
          isA<TransferRejected>().having(
            (e) => e.reason,
            'reason',
            TransferRejection.notFound,
          ),
        ),
      );
      storageChat = null;
      await expectLater(
        manager.enqueueUpload('/in/ok.bin'),
        throwsA(
          isA<TransferRejected>().having(
            (e) => e.reason,
            'reason',
            TransferRejection.storageNotReady,
          ),
        ),
      );
      expect(await repo.all(), isEmpty);
      expect(backend.uploads, isEmpty);
    });

    test('the same upload cannot be queued twice while active', () async {
      fs.files['/in/a.bin'] = 10;
      final first = await manager.enqueueUpload('/in/a.bin');
      await expectLater(
        manager.enqueueUpload('/in/a.bin'),
        throwsA(
          isA<DuplicateTransferException>().having(
            (e) => e.existingId,
            'existingId',
            first.id,
          ),
        ),
      );
      // A different folder is a different submission.
      final d = await h.folders.create(name: 'd');
      await manager.enqueueUpload('/in/a.bin', folderId: d.id);
      // After it finished the same file may be uploaded again.
      await backend.waitForUploads(2);
      backend.uploads[0].succeed(_sent(1));
      await reach(first.id, TransferState.succeeded);
      await manager.enqueueUpload('/in/a.bin');
    });
  });

  group('concurrency', () {
    test('never runs more than maxConcurrent; queue drains in order', () async {
      for (var i = 1; i <= 4; i++) {
        fs.files['/in/f$i.bin'] = 10;
      }
      final ids = <String>[];
      for (var i = 1; i <= 4; i++) {
        ids.add((await manager.enqueueUpload('/in/f$i.bin')).id);
      }
      await backend.waitForUploads(2);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(backend.uploads, hasLength(2));
      expect(manager.runningCount, 2);
      expect((await state(ids[2])).state, TransferState.queued);

      backend.uploads[0].succeed(_sent(1, name: 'f1.bin'));
      await backend.waitForUploads(3);
      expect(backend.uploadRequests[2].path, '/in/f3.bin');
      expect(backend.uploads, hasLength(3));

      backend.uploads[1].succeed(_sent(2, name: 'f2.bin'));
      await backend.waitForUploads(4);
      backend.uploads[2].succeed(_sent(3, name: 'f3.bin'));
      backend.uploads[3].succeed(_sent(4, name: 'f4.bin'));
      for (final id in ids) {
        await reach(id, TransferState.succeeded);
      }
      expect(manager.runningCount, 0);
    });
  });

  group('Wi-Fi only', () {
    test(
      'queued transfers wait without Wi-Fi and start when it returns',
      () async {
        final watcher = _FakeWatcher(unmetered: false);
        final guard = WifiGuard(manager: manager, watcher: watcher);
        await guard.setEnabled(true);
        expect(guard.waiting, isTrue);
        fs.files['/in/a.bin'] = 10;
        final t = await manager.enqueueUpload('/in/a.bin');
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(backend.uploads, isEmpty);
        expect((await state(t.id)).state, TransferState.queued);
        watcher.set(true);
        await backend.waitForUploads(1);
        backend.uploads[0].succeed(_sent(1, name: 'a.bin'));
        await reach(t.id, TransferState.succeeded);
        await guard.dispose();
      },
    );

    test(
      'losing Wi-Fi holds new transfers; switching the option off releases them',
      () async {
        final watcher = _FakeWatcher(unmetered: true);
        final guard = WifiGuard(manager: manager, watcher: watcher);
        await guard.setEnabled(true);
        expect(guard.waiting, isFalse);
        watcher.set(false);
        await Future<void>.delayed(Duration.zero);
        expect(manager.networkHold, isTrue);
        fs.files['/in/a.bin'] = 10;
        await manager.enqueueUpload('/in/a.bin');
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(backend.uploads, isEmpty);
        await guard.setEnabled(false);
        expect(manager.networkHold, isFalse);
        await backend.waitForUploads(1);
        await guard.dispose();
      },
    );

    test('with the option off, mobile data does not hold anything', () async {
      final guard = WifiGuard(
        manager: manager,
        watcher: _FakeWatcher(unmetered: false),
      );
      expect(guard.waiting, isFalse);
      fs.files['/in/a.bin'] = 10;
      await manager.enqueueUpload('/in/a.bin');
      await backend.waitForUploads(1);
      await guard.dispose();
    });
  });

  group('Phase 23: pause and limit', () {
    test('paused: nothing new starts, resume starts the queue', () async {
      manager.paused = true;
      fs.files['/in/a.bin'] = 10;
      final t = await manager.enqueueUpload('/in/a.bin');
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(backend.uploads, isEmpty);
      expect((await state(t.id)).state, TransferState.queued);
      manager.paused = false;
      await backend.waitForUploads(1);
      backend.uploads[0].succeed(_sent(1, name: 'a.bin'));
      await reach(t.id, TransferState.succeeded);
    });

    test('pausing does not interrupt a running transfer', () async {
      fs.files['/in/a.bin'] = 10;
      fs.files['/in/b.bin'] = 10;
      manager.maxConcurrent = 1;
      final a = await manager.enqueueUpload('/in/a.bin');
      await backend.waitForUploads(1);
      final b = await manager.enqueueUpload('/in/b.bin');
      manager.paused = true;
      backend.uploads[0].succeed(_sent(1, name: 'a.bin'));
      await reach(a.id, TransferState.succeeded);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(backend.uploads, hasLength(1));
      expect((await state(b.id)).state, TransferState.queued);
    });

    test('the limit is clamped to 1..4 and applies to the queue', () async {
      manager.maxConcurrent = 0;
      expect(manager.maxConcurrent, 1);
      manager.maxConcurrent = 99;
      expect(manager.maxConcurrent, 4);
      manager.maxConcurrent = 1;
      for (var i = 1; i <= 3; i++) {
        fs.files['/in/f$i.bin'] = 10;
        await manager.enqueueUpload('/in/f$i.bin');
      }
      await backend.waitForUploads(1);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(backend.uploads, hasLength(1));
      manager.maxConcurrent = 3; // raising it starts more at once
      await backend.waitForUploads(3);
    });
  });

  group('cancel', () {
    test('a queued transfer is cancelled without ever starting', () async {
      manager = build(maxConcurrent: 1);
      fs.files['/in/a.bin'] = 1;
      fs.files['/in/b.bin'] = 1;
      await manager.enqueueUpload('/in/a.bin');
      final second = await manager.enqueueUpload('/in/b.bin');
      await backend.waitForUploads(1);
      await manager.cancel(second.id);
      expect((await state(second.id)).state, TransferState.cancelled);
      backend.uploads.single.succeed(_sent(1));
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(backend.uploads, hasLength(1));
    });

    test('a running upload is cancelled through its handle', () async {
      fs.files['/in/a.bin'] = 1;
      final t = await manager.enqueueUpload('/in/a.bin');
      await backend.waitForUploads(1);
      await reach(t.id, TransferState.running);
      await manager.cancel(t.id);
      await reach(t.id, TransferState.cancelled);
      expect(backend.uploads.single.cancelCalls, 1);
      expect(await h.files.all(), isEmpty);
    });

    test('cancelling after success changes nothing', () async {
      fs.files['/in/a.bin'] = 1;
      final t = await manager.enqueueUpload('/in/a.bin');
      await backend.waitForUploads(1);
      backend.uploads.single.succeed(_sent(1));
      await reach(t.id, TransferState.succeeded);
      await manager.cancel(t.id);
      expect((await state(t.id)).state, TransferState.succeeded);
    });
  });

  group('failures and retry', () {
    test('a refusal fails the transfer; retry runs it again', () async {
      fs.files['/in/a.bin'] = 1;
      final t = await manager.enqueueUpload('/in/a.bin');
      await backend.waitForUploads(1);
      backend.uploads[0].fail(
        const TransferFailure(TransferFailureKind.rejected, 'FILE_TOO_BIG'),
      );
      await reach(t.id, TransferState.failed);
      final failed = await state(t.id);
      expect(failed.failureKind, TransferFailureKind.rejected);
      expect(failed.failureMessage, 'FILE_TOO_BIG');
      expect(delays, isEmpty, reason: 'refusals are not retried automatically');

      await manager.retry(t.id);
      await backend.waitForUploads(2);
      expect((await state(t.id)).attempt, 2);
      backend.uploads[1].succeed(_sent(1));
      await reach(t.id, TransferState.succeeded);
      expect((await state(t.id)).failureKind, isNull);
    });

    test('network failures are retried automatically, then give up', () async {
      fs.files['/in/a.bin'] = 1;
      final t = await manager.enqueueUpload('/in/a.bin');
      for (var i = 0; i < 3; i++) {
        await backend.waitForUploads(i + 1);
        backend.uploads[i].fail(
          const TransferFailure(TransferFailureKind.network, 'offline'),
        );
        if (i < 2) {
          await eventually(() async => (await state(t.id)).attempt == i + 2);
        }
      }
      await reach(t.id, TransferState.failed);
      expect(backend.uploads, hasLength(3)); // 1 try + 2 automatic retries
      expect(delays, hasLength(2));
      expect((await state(t.id)).failureKind, TransferFailureKind.network);
    });

    test('a network failure that recovers ends as success', () async {
      fs.files['/in/a.bin'] = 1;
      final t = await manager.enqueueUpload('/in/a.bin');
      await backend.waitForUploads(1);
      backend.uploads[0].fail(
        const TransferFailure(TransferFailureKind.network, 'offline'),
      );
      await backend.waitForUploads(2);
      backend.uploads[1].succeed(_sent(9));
      await reach(t.id, TransferState.succeeded);
      expect((await state(t.id)).attempt, 2);
    });

    test('flood wait uses the delay Telegram asked for', () async {
      fs.files['/in/a.bin'] = 1;
      await manager.enqueueUpload('/in/a.bin');
      await backend.waitForUploads(1);
      backend.uploads[0].fail(
        const TransferFailure(
          TransferFailureKind.rateLimited,
          'FLOOD_WAIT_7',
          Duration(seconds: 7),
        ),
      );
      await backend.waitForUploads(2);
      expect(delays.single, const Duration(seconds: 7));
    });

    test('an unexpected error becomes an unknown failure', () async {
      fs.files['/in/a.bin'] = 1;
      final t = await manager.enqueueUpload('/in/a.bin');
      await backend.waitForUploads(1);
      backend.uploads[0].fail(StateError('boom secret-looking text'));
      await reach(t.id, TransferState.failed);
      final f = await state(t.id);
      expect(f.failureKind, TransferFailureKind.unknown);
      expect(f.failureMessage, 'StateError'); // only the type is stored
    });

    test(
      'source deleted before the upload starts is a local-file failure',
      () async {
        manager = build(maxConcurrent: 1);
        fs.files['/in/a.bin'] = 1;
        fs.files['/in/b.bin'] = 1;
        await manager.enqueueUpload('/in/a.bin');
        final b = await manager.enqueueUpload('/in/b.bin');
        await backend.waitForUploads(1);
        fs.files.remove('/in/b.bin');
        backend.uploads[0].succeed(_sent(1));
        await reach(b.id, TransferState.failed);
        expect((await state(b.id)).failureKind, TransferFailureKind.localFile);
      },
    );

    test('retry of a succeeded transfer is ignored', () async {
      fs.files['/in/a.bin'] = 1;
      final t = await manager.enqueueUpload('/in/a.bin');
      await backend.waitForUploads(1);
      backend.uploads[0].succeed(_sent(1));
      await reach(t.id, TransferState.succeeded);
      await manager.retry(t.id);
      expect((await state(t.id)).state, TransferState.succeeded);
      expect(backend.uploads, hasLength(1));
    });
  });

  group('restart recovery', () {
    test(
      'active transfers become interrupted and are retried only on request',
      () async {
        fs.files['/in/a.bin'] = 1;
        fs.files['/in/b.bin'] = 1;
        final a = await manager.enqueueUpload('/in/a.bin');
        await manager.enqueueUpload('/in/b.bin');
        await backend.waitForUploads(2);
        await reach(a.id, TransferState.running);

        // "Restart": a new manager over the same database and a new backend.
        await manager.dispose();
        backend = FakeTransferBackend();
        manager = build();
        final changed = await manager.recover();
        expect(changed, 2);
        for (final t in await repo.all()) {
          expect(t.state, TransferState.interrupted);
        }
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(backend.uploads, isEmpty, reason: 'no silent re-upload');

        await manager.retry(a.id);
        await backend.waitForUploads(1);
        backend.uploads.single.succeed(_sent(3));
        await reach(a.id, TransferState.succeeded);
      },
    );
  });

  group('downloads', () {
    Future<FileRecord> remoteFileRecord({
      String name = 'doc.pdf',
      int size = 40,
    }) => h.addFile(name, message: 500, size: size);

    test(
      'copies from the cache via a .part file, then releases the cache',
      () async {
        final f = await remoteFileRecord();
        final t = await manager.enqueueDownload(f.id, directory: '/out');
        await backend.waitForDownloads(1);
        expect(backend.downloadKeys.single, f.remote);

        fs.files['/cache/doc'] = 40;
        backend.downloads.single.emit(20, 40);
        await eventually(() async => (await state(t.id)).doneBytes == 20);
        backend.downloads.single.succeed('/cache/doc');
        await reach(t.id, TransferState.succeeded);

        final dest = p.join('/out', 'doc.pdf');
        expect(fs.copies.single, ('/cache/doc', '$dest.part'));
        expect(fs.files.containsKey(dest), isTrue);
        expect(fs.files.containsKey('$dest.part'), isFalse);
        expect(backend.released, [f.remote]);
        expect((await state(t.id)).localPath, dest);
        expect((await state(t.id)).doneBytes, 40);
      },
    );

    test('never overwrites an existing file', () async {
      final f = await remoteFileRecord();
      fs.files[p.join('/out', 'doc.pdf')] = 1;
      final t = await manager.enqueueDownload(f.id, directory: '/out');
      await backend.waitForDownloads(1);
      fs.files['/cache/doc'] = 40;
      backend.downloads.single.succeed('/cache/doc');
      await reach(t.id, TransferState.succeeded);
      expect((await state(t.id)).localPath, p.join('/out', 'doc (2).pdf'));
      expect(fs.files[p.join('/out', 'doc.pdf')], 1);
    });

    test('a failed cache release does not fail the download', () async {
      backend.releaseFails = true;
      final f = await remoteFileRecord();
      final t = await manager.enqueueDownload(f.id, directory: '/out');
      await backend.waitForDownloads(1);
      fs.files['/cache/doc'] = 40;
      backend.downloads.single.succeed('/cache/doc');
      await reach(t.id, TransferState.succeeded);
    });

    test(
      'disk full: the partial file is removed and the transfer fails',
      () async {
        final f = await remoteFileRecord();
        final t = await manager.enqueueDownload(f.id, directory: '/out');
        await backend.waitForDownloads(1);
        fs.failCopy = true;
        backend.downloads.single.succeed('/cache/doc');
        await reach(t.id, TransferState.failed);
        expect((await state(t.id)).failureKind, TransferFailureKind.storage);
        expect(fs.deleted, [p.join('/out', 'doc.pdf.part')]);
        expect(
          backend.released,
          isEmpty,
          reason: 'keep the cache for the retry',
        );
      },
    );

    test('message gone from Telegram -> remote-missing failure', () async {
      final f = await remoteFileRecord();
      final t = await manager.enqueueDownload(f.id, directory: '/out');
      await backend.waitForDownloads(1);
      backend.downloads.single.fail(
        const TransferFailure(TransferFailureKind.remoteMissing, 'gone'),
      );
      await reach(t.id, TransferState.failed);
      expect(
        (await state(t.id)).failureKind,
        TransferFailureKind.remoteMissing,
      );
      expect(fs.copies, isEmpty);
    });

    test('cancelling a running download', () async {
      final f = await remoteFileRecord();
      final t = await manager.enqueueDownload(f.id, directory: '/out');
      await backend.waitForDownloads(1);
      await reach(t.id, TransferState.running);
      await manager.cancel(t.id);
      await reach(t.id, TransferState.cancelled);
      expect(fs.copies, isEmpty);
    });

    test('missing or unknown files are rejected; duplicates refused', () async {
      final f = await remoteFileRecord();
      await h.files.setState(f.id, FileState.missing);
      await expectLater(
        manager.enqueueDownload(f.id, directory: '/out'),
        throwsA(
          isA<TransferRejected>().having(
            (e) => e.reason,
            'reason',
            TransferRejection.notDownloadable,
          ),
        ),
      );
      await expectLater(
        manager.enqueueDownload('nope', directory: '/out'),
        throwsA(
          isA<TransferRejected>().having(
            (e) => e.reason,
            'reason',
            TransferRejection.notFound,
          ),
        ),
      );
      await h.files.setState(f.id, FileState.present);
      await manager.enqueueDownload(f.id, directory: '/out');
      await expectLater(
        manager.enqueueDownload(f.id, directory: '/out'),
        throwsA(isA<DuplicateTransferException>()),
      );
    });
  });

  test('changes stream reports state transitions in order', () async {
    fs.files['/in/a.bin'] = 1;
    final seen = <TransferState>[];
    final sub = manager.changes.listen((t) => seen.add(t.state));
    addTearDown(sub.cancel);
    final t = await manager.enqueueUpload('/in/a.bin');
    await backend.waitForUploads(1);
    backend.uploads.single.succeed(_sent(1));
    await reach(t.id, TransferState.succeeded);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(seen.first, TransferState.queued);
    expect(seen.last, TransferState.succeeded);
    expect(seen, contains(TransferState.running));
  });
}

class _FakeWatcher implements NetworkWatcher {
  _FakeWatcher({required this.unmetered});

  bool unmetered;
  final _c = StreamController<bool>.broadcast();

  void set(bool v) {
    unmetered = v;
    _c.add(v);
  }

  @override
  Future<bool> onUnmetered() async => unmetered;

  @override
  Stream<bool> get changes => _c.stream;
}
