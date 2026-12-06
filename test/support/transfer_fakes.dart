import 'dart:async';

import 'package:cloudora/domain/index/entry_names.dart';
import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/domain/transfers/transfer_models.dart';
import 'package:cloudora/domain/transfers/transfer_ports.dart';
import 'package:path/path.dart' as p;

/// A transfer the test controls by hand.
class FakeHandle<T> implements TransferHandle<T> {
  final _result = Completer<T>();
  final _progress = StreamController<TransferProgress>.broadcast();
  var cancelCalls = 0;

  @override
  Stream<TransferProgress> get progress => _progress.stream;

  @override
  Future<T> get result => _result.future;

  void emit(int done, int total) =>
      _progress.add(TransferProgress(done, total));

  void succeed(T value) {
    if (!_result.isCompleted) _result.complete(value);
  }

  void fail(Object error) {
    if (!_result.isCompleted) _result.completeError(error);
  }

  @override
  Future<void> cancel() async {
    cancelCalls++;
    fail(const TransferCancelled());
  }
}

class FakeTransferBackend implements TransferBackend {
  final uploadRequests = <UploadRequest>[];
  final uploads = <FakeHandle<UploadedFile>>[];
  final downloadKeys = <RemoteKey>[];
  final downloads = <FakeHandle<String>>[];
  final released = <RemoteKey>[];
  var releaseFails = false;

  @override
  TransferHandle<UploadedFile> startUpload(UploadRequest request) {
    uploadRequests.add(request);
    final h = FakeHandle<UploadedFile>();
    uploads.add(h);
    return h;
  }

  @override
  TransferHandle<String> startDownload(RemoteKey key, {int expectedSize = 0}) {
    downloadKeys.add(key);
    final h = FakeHandle<String>();
    downloads.add(h);
    return h;
  }

  @override
  Future<void> releaseDownload(RemoteKey key) async {
    released.add(key);
    if (releaseFails) throw StateError('cache');
  }

  Future<void> waitForUploads(int n) => _until(() => uploads.length >= n);
  Future<void> waitForDownloads(int n) => _until(() => downloads.length >= n);
}

Future<void> _until(bool Function() condition) async {
  for (var i = 0; i < 400; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  throw StateError('Condition not reached in time');
}

/// Polls until [condition] is true (up to ~2 s).
Future<void> eventually(FutureOr<bool> Function() condition) async {
  for (var i = 0; i < 400; i++) {
    if (await condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  throw StateError('Condition not reached in time');
}

class MemoryFileSystem implements LocalFileSystem {
  final files = <String, int>{};
  final copies = <(String, String)>[];
  final deleted = <String>[];
  var failCopy = false;

  @override
  Future<bool> exists(String path) async => files.containsKey(path);

  @override
  Future<int> length(String path) async => files[path] ?? -1;

  @override
  Future<void> copy(String from, String to) async {
    if (failCopy) {
      throw const TransferFailure(TransferFailureKind.storage, 'disk full');
    }
    copies.add((from, to));
    files[to] = files[from] ?? 1;
  }

  @override
  Future<void> rename(String from, String to) async {
    files[to] = files.remove(from) ?? 0;
  }

  @override
  Future<void> delete(String path) async {
    deleted.add(path);
    files.remove(path);
  }

  @override
  Future<void> ensureParent(String path) async {}

  @override
  Future<String> uniquePath(String directory, String fileName) async {
    final name = uniqueName(
      fileName,
      (c) => files.containsKey(p.join(directory, c)),
    );
    return p.join(directory, name);
  }
}
