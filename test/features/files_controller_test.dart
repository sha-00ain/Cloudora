import 'package:cloudora/domain/connectivity/connection_monitor.dart';
import 'package:cloudora/domain/index/file_categories.dart';
import 'package:cloudora/domain/index/file_query.dart';
import 'package:cloudora/domain/index/index_exceptions.dart';
import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/domain/transfers/transfer_models.dart';
import 'package:cloudora/features/files/files_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/files_fixture.dart';
import '../support/index_harness.dart';
import '../support/transfer_fakes.dart';

void main() {
  late FilesFixture fx;
  late FilesController c;

  Future<void> startReady() async {
    await c.start();
    await eventually(() => c.status == FilesStatus.ready && !c.refreshing);
    c.takeNotice();
  }

  setUp(() {
    fx = FilesFixture();
    c = FilesController(services: fx.services, picker: fx.picker);
  });
  tearDown(() async {
    c.dispose();
    await fx.dispose();
  });

  group('start and setup', () {
    test('no storage channel yet -> needs setup, nothing is created', () async {
      fx.remote.chat = null;
      await c.start();
      expect(c.status, FilesStatus.needsSetup);
      expect(fx.remote.createCalls, 0);
    });

    test('creating the channel makes the screen ready', () async {
      fx.remote.chat = null;
      await c.start();
      await c.setupChannel();
      await eventually(() => c.status == FilesStatus.ready);
      expect(fx.remote.createCalls, 1);
      expect(c.busy, isFalse);
    });

    test('a failed creation reports it and stays on setup', () async {
      fx.remote.chat = null;
      fx.remote.createError = StateError('x');
      await c.start();
      await c.setupChannel();
      expect(c.status, FilesStatus.needsSetup);
      expect(c.takeNotice(), FilesNotice.setupFailed);
      expect(c.busy, isFalse);
    });

    test('discovered channels can be adopted', () async {
      fx.remote.chat = null;
      fx.remote.candidates = [const StorageChatCandidate(-5, 'Cloudora')];
      await c.start();
      await c.findExistingChannels();
      expect(c.candidatesSearched, isTrue);
      expect(c.candidates.single.chatId, -5);
      await c.adoptChannel(-5);
      await eventually(() => c.status == FilesStatus.ready);
      expect(fx.remote.chat, -5);
    });

    test('an existing channel starts ready and indexes quietly', () async {
      fx.remote.listing = RemoteListing(
        chatId: IndexHarness.chatId,
        files: [remoteFile(1, name: 'hello.txt')],
        complete: true,
      );
      await c.start();
      await eventually(() => c.files.length == 1);
      expect(c.files.single.name, 'hello.txt');
      expect(c.takeNotice(), isNull, reason: 'background refresh is silent');
    });
  });

  group('refresh', () {
    test('reports what changed', () async {
      await startReady();
      fx.remote.listing = RemoteListing(
        chatId: IndexHarness.chatId,
        files: [
          remoteFile(1),
          remoteFile(2, name: 'b.txt'),
        ],
        complete: true,
      );
      await c.refresh();
      expect(c.takeNotice(), FilesNotice.refreshed);
      expect(c.lastAdded, 2);
      expect(c.files, hasLength(2));
    });

    test('failure keeps the data and says so', () async {
      await startReady();
      await fx.h.addFile('keep.txt', message: 9);
      await c.openFolder(null);
      fx.remote.listError = StateError('offline');
      await c.refresh();
      expect(c.takeNotice(), FilesNotice.refreshFailed);
      expect(c.files.single.name, 'keep.txt');
      expect(c.files.single.state, FileState.present);
    });

    test(
      'a vanished channel returns to setup, nothing is auto-created',
      () async {
        await startReady();
        fx.remote.listError = const StorageChatMissingException('gone');
        await c.refresh();
        expect(c.status, FilesStatus.needsSetup);
        expect(fx.remote.createCalls, 0);
      },
    );
  });

  group('folders and files', () {
    test('create, open, go up and breadcrumb trail', () async {
      await startReady();
      await c.createFolder('Docs');
      expect(c.folders.single.name, 'Docs');
      await c.openFolder(c.folders.single.id);
      await c.createFolder('Work');
      await c.openFolder(c.folders.single.id);
      expect(c.trail.map((f) => f.name), ['Docs', 'Work']);
      await c.goUp();
      expect(c.trail.map((f) => f.name), ['Docs']);
      await c.goUp();
      expect(c.folderId, isNull);
      expect(c.trail, isEmpty);
    });

    test('bad and duplicate names produce notices, not crashes', () async {
      await startReady();
      await c.createFolder('Docs');
      c.takeNotice();
      await c.createFolder('docs');
      expect(c.takeNotice(), FilesNotice.nameExists);
      await c.createFolder('a/b');
      expect(c.takeNotice(), FilesNotice.invalidName);
      expect(c.folders, hasLength(1));
    });

    test('rename and remove folder keep files on Telegram', () async {
      await startReady();
      await c.createFolder('Docs');
      final id = c.folders.single.id;
      await fx.h.addFile('a.txt', folderId: id, message: 1);
      await c.renameFolder(id, 'Papers');
      expect(c.folders.single.name, 'Papers');
      await c.removeFolder(id, FolderRemoval.moveContentsUp);
      expect(c.folders, isEmpty);
      expect(c.files.single.name, 'a.txt');
      expect(c.files.single.remote, const RemoteKey(IndexHarness.chatId, 1));
    });

    test('trash and rename files', () async {
      await startReady();
      final f = await fx.h.addFile('a.txt', message: 1);
      await c.openFolder(null);
      await c.renameFile(f.id, 'b.txt');
      expect(c.files.single.name, 'b.txt');
      await c.trashFile(f.id);
      expect(c.files, isEmpty);
      expect((await fx.h.files.get(f.id))!.isTrashed, isTrue);
    });

    test('a folder removed elsewhere returns the view to the root', () async {
      await startReady();
      await c.createFolder('Docs');
      final id = c.folders.single.id;
      await c.openFolder(id);
      await fx.h.folders.remove(id, mode: FolderRemoval.moveContentsUp);
      await c.openFolder(id);
      expect(c.folderId, isNull);
    });
  });

  group('transfers', () {
    test(
      'upload: picked files are queued; success shows the new file',
      () async {
        await startReady();
        fx.fs.files['/in/a.bin'] = 10;
        fx.picker.next = ['/in/a.bin'];
        await c.pickAndUpload();
        expect(c.takeNotice(), FilesNotice.uploadStarted);
        await fx.backend.waitForUploads(1);
        expect(c.transfers.single.kind, TransferKind.upload);

        fx.backend.uploads.single.succeed(remoteFile(5, name: 'a.bin'));
        await eventually(() => c.files.any((f) => f.name == 'a.bin'));
        expect(c.activeTransfers, 0);
      },
    );

    test('upload goes into the folder being viewed', () async {
      await startReady();
      await c.createFolder('Docs');
      await c.openFolder(c.folders.single.id);
      fx.fs.files['/in/a.bin'] = 10;
      fx.picker.next = ['/in/a.bin'];
      await c.pickAndUpload();
      await fx.backend.waitForUploads(1);
      fx.backend.uploads.single.succeed(remoteFile(5, name: 'a.bin'));
      await eventually(() => c.files.length == 1);
      expect(c.files.single.folderId, c.folderId);
    });

    test(
      'a missing source is reported; a cancelled picker does nothing',
      () async {
        await startReady();
        fx.picker.next = ['/in/nope.bin'];
        await c.pickAndUpload();
        expect(c.takeNotice(), FilesNotice.sourceMissing);
        fx.picker.next = [];
        await c.pickAndUpload();
        expect(c.takeNotice(), isNull);
        expect(c.transfers, isEmpty);
      },
    );

    test('the same file twice is a duplicate notice', () async {
      await startReady();
      fx.fs.files['/in/a.bin'] = 10;
      fx.picker.next = ['/in/a.bin'];
      await c.pickAndUpload();
      c.takeNotice();
      await c.pickAndUpload();
      expect(c.takeNotice(), FilesNotice.duplicateTransfer);
      expect(c.transfers, hasLength(1));
    });

    test(
      'download goes to the download folder; missing files are refused',
      () async {
        await startReady();
        final f = await fx.h.addFile('doc.pdf', message: 3);
        await c.download(f);
        expect(c.takeNotice(), FilesNotice.downloadStarted);
        await fx.backend.waitForDownloads(1);
        expect(c.transfers.single.localPath, endsWith('doc.pdf'));
        expect(c.transfers.single.localPath, startsWith('/downloads'));

        final gone = await fx.h.files.setState(f.id, FileState.missing);
        await c.cancelTransfer(c.transfers.single.id);
        await eventually(() => c.activeTransfers == 0);
        await c.download(gone);
        expect(c.takeNotice(), FilesNotice.notDownloadable);
      },
    );

    test('retry and clear finished', () async {
      await startReady();
      fx.fs.files['/in/a.bin'] = 10;
      fx.picker.next = ['/in/a.bin'];
      await c.pickAndUpload();
      await fx.backend.waitForUploads(1);
      fx.backend.uploads[0].fail(
        const TransferFailure(TransferFailureKind.rejected, 'FILE_TOO_BIG'),
      );
      await eventually(() => c.transfers.single.state == TransferState.failed);
      await c.retryTransfer(c.transfers.single.id);
      await fx.backend.waitForUploads(2);
      fx.backend.uploads[1].fail(
        const TransferFailure(TransferFailureKind.rejected, 'FILE_TOO_BIG'),
      );
      await eventually(() => c.transfers.single.state == TransferState.failed);
      await c.clearFinishedTransfers();
      expect(c.transfers, isEmpty);
    });

    test('retry all failed and cancel all active', () async {
      await startReady();
      fx.fs.files['/in/a.bin'] = 10;
      fx.fs.files['/in/b.bin'] = 10;
      fx.picker.next = ['/in/a.bin', '/in/b.bin'];
      await c.pickAndUpload();
      await fx.backend.waitForUploads(2);
      for (final u in fx.backend.uploads.take(2)) {
        u.fail(const TransferFailure(TransferFailureKind.rejected, 'X'));
      }
      await eventually(
        () => c.transfers.every((t) => t.state == TransferState.failed),
      );
      expect(c.transferSummary.failed, 2);

      await c.retryFailedTransfers();
      await fx.backend.waitForUploads(4);
      await eventually(() => c.transferSummary.failed == 0);
      expect(c.transferSummary.active, 2);

      await c.cancelActiveTransfers();
      await eventually(() => c.activeTransfers == 0);
      // Cancelled by the user: not counted as failed, so "retry failed" skips them.
      expect(c.transferSummary.failed, 0);
    });

    test('start-up marks transfers left running as interrupted', () async {
      fx.fs.files['/in/a.bin'] = 10;
      await startReady();
      fx.picker.next = ['/in/a.bin'];
      await c.pickAndUpload();
      await fx.backend.waitForUploads(1);

      // A second controller over the same database = app restart.
      final again = FilesController(services: fx.services, picker: fx.picker);
      addTearDown(again.dispose);
      await again.start();
      expect(again.transfers.single.state, TransferState.interrupted);
    });
  });

  group('Phase 4: views, selection, batch actions', () {
    test('search, sort and category filter change the listing', () async {
      await fx.h.addFile('b.txt', size: 5);
      await fx.h.addFile('a.png', size: 50);
      await startReady();
      expect(c.files.map((f) => f.name), ['a.png', 'b.txt']);
      await c.setSort(FileSort.size, desc: true);
      expect(c.files.map((f) => f.name), ['a.png', 'b.txt']);
      await c.setSort(FileSort.size, desc: false);
      expect(c.files.map((f) => f.name), ['b.txt', 'a.png']);
      await c.setCategoryFilter(FileCategory.image);
      expect(c.files.map((f) => f.name), ['a.png']);
      await c.setCategoryFilter(null);
      await c.search('B.T');
      expect(c.inFolderView, isFalse);
      expect(c.files.map((f) => f.name), ['b.txt']);
      await c.search('');
      expect(c.inFolderView, isTrue);
    });

    test('search spans folders; opening a folder resets the view', () async {
      final d = await fx.h.folders.create(name: 'd');
      await fx.h.addFile('deep.txt', folderId: d.id);
      await startReady();
      await c.search('deep');
      expect(c.files.map((f) => f.name), ['deep.txt']);
      await c.openFolder(d.id);
      expect(c.searchText, '');
      expect(c.trail.single.name, 'd');
    });

    test('stars, tags and the Starred collection', () async {
      final a = await fx.h.addFile('a.txt');
      await fx.h.addFile('b.txt');
      await startReady();
      await c.toggleStar(c.files.first);
      expect(c.files.first.starred, isTrue);
      await c.showCollection(SmartCollection.starred);
      expect(c.files.map((f) => f.id), [a.id]);
      await c.addTag(a.id, 'work');
      expect(c.tags.single.name, 'work');
      expect(c.fileTags[a.id]!.single.name, 'work');
      await c.showTag(c.tags.single.id);
      expect(c.files.map((f) => f.id), [a.id]);
      await c.deleteTag(c.tags.single.id);
      expect(c.tagId, isNull);
    });

    test('selection survives sorting but drops vanished files', () async {
      final a = await fx.h.addFile('a.txt');
      await fx.h.addFile('b.txt');
      await startReady();
      c.toggleSelected(a.id);
      expect(c.selecting, isTrue);
      await c.setSort(FileSort.size);
      expect(c.selection, {a.id});
      c.selectAll();
      expect(c.selection.length, 2);
      c.clearSelection();
      expect(c.selecting, isFalse);
    });

    test('batch trash, restore from the Trash view, and move', () async {
      final d = await fx.h.folders.create(name: 'd');
      final a = await fx.h.addFile('a.txt');
      final b = await fx.h.addFile('b.txt');
      await startReady();
      c.selectAll();
      await c.trashSelected();
      expect(c.files, isEmpty);
      expect(c.takeNotice(), FilesNotice.movedToTrash);
      await c.showCollection(SmartCollection.trash);
      expect(c.files.length, 2);
      expect(c.inTrash, isTrue);
      c.toggleSelected(a.id);
      await c.restoreSelected();
      expect(c.files.map((f) => f.id), [b.id]);
      await c.showCollection(null);
      c.toggleSelected(a.id);
      await c.moveSelected(d.id);
      expect(c.takeNotice(), FilesNotice.moved);
      expect((await fx.h.files.get(a.id))!.folderId, d.id);
      expect(fx.deleter.calls, isEmpty);
    });

    test(
      'purge deletes on Telegram only after the user selects trash',
      () async {
        final a = await fx.h.addFile('a.txt', message: 11);
        await startReady();
        c.toggleSelected(a.id);
        await c.purgeSelected(); // live file: refused
        expect(c.takeNotice(), FilesNotice.partialFailure);
        expect(fx.deleter.calls, isEmpty);
        await c.trashFile(a.id);
        await c.showCollection(SmartCollection.trash);
        c.selectAll();
        await c.purgeSelected();
        expect(fx.deleter.calls.single.$2, [11]);
        expect(c.files, isEmpty);
        expect(c.takeNotice(), FilesNotice.deletedForever);
      },
    );

    test('a failed purge keeps the files in the trash', () async {
      final a = await fx.h.addFile('a.txt', message: 5);
      await startReady();
      await c.trashFile(a.id);
      await c.showCollection(SmartCollection.trash);
      fx.deleter.error = StateError('x');
      c.selectAll();
      await c.purgeSelected();
      expect(c.takeNotice(), FilesNotice.partialFailure);
      expect(c.files, hasLength(1));
    });

    test('batch download enqueues each selected file', () async {
      await startReady();
      final a = await fx.h.addFile('a.txt');
      final b = await fx.h.addFile('b.txt');
      await c.openFolder(null);
      c.toggleSelected(a.id);
      c.toggleSelected(b.id);
      await c.downloadSelected();
      await fx.backend.waitForDownloads(1);
      expect(c.selecting, isFalse);
      await eventually(() => c.transfers.length == 2);
    });

    test('preview marks the file as recently opened', () async {
      final a = await fx.h.addFile('n.txt', message: 3);
      await startReady();
      final fut = c.openPreview(c.files.single);
      await fx.backend.waitForDownloads(1);
      fx.backend.downloads.single.succeed('/cache/n.txt');
      final p = await fut;
      expect(p!.text, 'hello');
      expect((await fx.h.files.get(a.id))!.lastOpenedAt, isNotNull);
    });

    test('a failed preview reports a notice', () async {
      await fx.h.addFile('n.txt', message: 3);
      await startReady();
      final fut = c.openPreview(c.files.single);
      await fx.backend.waitForDownloads(1);
      fx.backend.downloads.single.fail(StateError('x'));
      expect(await fut, isNull);
      expect(c.takeNotice(), FilesNotice.previewFailed);
      expect(c.previewError, contains('StateError'));
    });
  });

  group('Phase 5: offline, errors, sharing, cache', () {
    test('a failing start shows the error state and can be retried', () async {
      fx.remote.chatError = StateError('db');
      await c.start();
      expect(c.status, FilesStatus.error);
      fx.remote.chatError = null;
      await c.retryStart();
      await eventually(() => c.status == FilesStatus.ready);
    });

    test(
      'connection changes are tracked; coming back online refreshes',
      () async {
        await startReady();
        final calls = fx.remote.listCalls;
        fx.connection.set(ConnectionStatus.offline);
        await eventually(() => c.offline);
        fx.connection.set(ConnectionStatus.online);
        await eventually(() => fx.remote.listCalls > calls);
        expect(c.offline, isFalse);
      },
    );

    test('a failed refresh keeps the saved index and sets the flag', () async {
      await fx.h.addFile('keep.txt');
      await startReady();
      fx.remote.listError = StateError('net');
      await c.refresh();
      expect(c.refreshFailed, isTrue);
      expect(c.files.single.name, 'keep.txt');
      fx.remote.listError = null;
      await c.refresh();
      expect(c.refreshFailed, isFalse);
    });

    test('uploadPaths (drop / share sheet) queues each file', () async {
      await startReady();
      fx.fs.files['/in/a.bin'] = 10;
      fx.fs.files['/in/b.bin'] = 20;
      await c.uploadPaths(['/in/a.bin', '/in/b.bin']);
      expect(c.takeNotice(), FilesNotice.uploadStarted);
      await fx.backend.waitForUploads(2);
    });

    test('uploadPaths before setup is refused, nothing is queued', () async {
      fx.remote.chat = null;
      await c.start();
      fx.fs.files['/in/a.bin'] = 10;
      await c.uploadPaths(['/in/a.bin']);
      expect(c.takeNotice(), FilesNotice.storageNotReady);
      expect(fx.backend.uploadRequests, isEmpty);
    });

    test('uploadPaths reports a missing file', () async {
      await startReady();
      await c.uploadPaths(['/nope.bin']);
      expect(c.takeNotice(), FilesNotice.sourceMissing);
    });

    test('cache: stats, clear, and refusal while transfers run', () async {
      await startReady();
      expect((await c.cacheStats())!.bytes, 5000);
      expect((await c.clearCache())!.bytes, 5000);
      expect(c.takeNotice(), FilesNotice.cacheCleared);
      expect(fx.cache.clearCalls, 1);

      fx.fs.files['/in/a.bin'] = 10;
      await c.uploadPaths(['/in/a.bin']);
      await fx.backend.waitForUploads(1);
      await eventually(() => c.activeTransfers > 0);
      c.takeNotice();
      expect(await c.clearCache(), isNull);
      expect(c.takeNotice(), FilesNotice.cacheBusy);
      expect(fx.cache.clearCalls, 1);
    });

    test(
      'queue pause and parallel limit are applied and the limit saved',
      () async {
        await startReady();
        c.setQueuePaused(true);
        expect(c.queuePaused, isTrue);
        fx.fs.files['/in/a.bin'] = 10;
        await c.uploadPaths(['/in/a.bin']);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(fx.backend.uploadRequests, isEmpty);
        c.setQueuePaused(false);
        await fx.backend.waitForUploads(1);
        await c.setParallelLimit(3);
        expect(c.parallelLimit, 3);
        expect(await fx.h.db.read(FilesController.parallelKey), '3');
      },
    );

    test('cache failures are reported, not thrown', () async {
      await startReady();
      fx.cache.error = StateError('x');
      expect(await c.cacheStats(), isNull);
      expect(await c.clearCache(), isNull);
      expect(c.takeNotice(), FilesNotice.actionFailed);
    });
  });

  group('Phase 6: recovery and upload placement', () {
    test('a reset index is announced once after start', () async {
      final fx2 = FilesFixture(indexRecovered: true);
      final c2 = FilesController(services: fx2.services, picker: fx2.picker);
      addTearDown(() async {
        c2.dispose();
        await fx2.dispose();
      });
      await c2.start();
      await eventually(() => c2.status == FilesStatus.ready);
      expect(c2.takeNotice(), FilesNotice.indexRecovered);
      expect(c2.takeNotice(), isNull);
    });

    test('uploads from a collection view go to the top level', () async {
      final d = await fx.h.folders.create(name: 'd');
      await startReady();
      await c.openFolder(d.id);
      fx.fs.files['/in/a.bin'] = 10;
      await c.uploadPaths(['/in/a.bin']);
      await fx.backend.waitForUploads(1);
      expect(fx.backend.uploadRequests.single.caption, contains('"p":"/d"'));

      await c.showCollection(SmartCollection.starred);
      fx.fs.files['/in/b.bin'] = 10;
      await c.uploadPaths(['/in/b.bin']);
      await fx.backend.waitForUploads(2);
      expect(fx.backend.uploadRequests.last.caption, contains('"p":"/"'));
    });
  });
}
