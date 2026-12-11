import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';

enum DownloadState { downloading, done, failed, cancelled }

class DownloadItem {
  DownloadItem({
    required this.fileId,
    required this.name,
    required this.size,
    required this.kind,
  });

  final int fileId;
  final String name;
  final int size;
  final MessageKind kind;
  DownloadState state = DownloadState.downloading;
  int downloaded = 0;
  String? path;
  String? savedTo;

  double? get fraction =>
      size <= 0 ? null : (downloaded / size).clamp(0.0, 1.0);
}

/// The list behind the Downloads page: what is being fetched from Telegram
/// right now, what finished, and what failed. One per chat gateway.
class DownloadManager extends ChangeNotifier {
  DownloadManager(
    this.gateway, {
    this.pollEvery = const Duration(milliseconds: 600),
    Future<Directory?> Function()? downloadsDir,
  }) : _downloadsDir = downloadsDir ?? _defaultDownloadsDir;

  static final _byGateway = Expando<DownloadManager>();

  /// The shared manager of [gateway].
  static DownloadManager of(ChatGateway gateway) =>
      _byGateway[gateway] ??= DownloadManager(gateway);

  final ChatGateway gateway;
  final Duration pollEvery;
  final Future<Directory?> Function() _downloadsDir;
  final _items = <int, DownloadItem>{};
  Timer? _timer;
  bool _disposed = false;

  static Future<Directory?> _defaultDownloadsDir() async {
    try {
      return await getDownloadsDirectory() ??
          await getExternalStorageDirectory();
    } on Object {
      return null;
    }
  }

  List<DownloadItem> get items => _items.values.toList().reversed.toList();
  int get activeCount =>
      _items.values.where((i) => i.state == DownloadState.downloading).length;
  bool get isEmpty => _items.isEmpty;

  /// Starts fetching [a] (no-op while it is already on its way).
  Future<void> start(ChatAttachment a, MessageKind kind) async {
    final existing = _items[a.fileId];
    if (existing != null && existing.state == DownloadState.downloading) return;
    final item = DownloadItem(
      fileId: a.fileId,
      name: a.name,
      size: a.size,
      kind: kind,
    );
    _items.remove(a.fileId);
    _items[a.fileId] = item;
    notifyListeners();
    try {
      await gateway.startDownload(a.fileId);
    } on Object {
      item.state = DownloadState.failed;
      notifyListeners();
      return;
    }
    _arm();
  }

  /// Re-issues the download of an item that should still be running (the
  /// stream player cancels TDLib's transfer when it closes).
  Future<void> resumeActive(int fileId) async {
    final item = _items[fileId];
    if (item == null || item.state != DownloadState.downloading) return;
    try {
      await gateway.startDownload(fileId);
    } on Object {
      item.state = DownloadState.failed;
      notifyListeners();
    }
  }

  Future<void> retry(int fileId) async {
    final old = _items[fileId];
    if (old == null) return;
    await start(
      ChatAttachment(fileId: fileId, name: old.name, size: old.size, mime: ''),
      old.kind,
    );
  }

  Future<void> cancel(int fileId) async {
    final item = _items[fileId];
    if (item == null || item.state != DownloadState.downloading) return;
    item.state = DownloadState.cancelled;
    if (activeCount == 0) {
      _timer?.cancel();
      _timer = null;
    }
    notifyListeners();
    try {
      await gateway.cancelDownload(fileId);
    } on Object {
      // Already finished or gone.
    }
  }

  void remove(int fileId) {
    if (_items.remove(fileId) != null) notifyListeners();
  }

  void clearFinished() {
    _items.removeWhere((_, i) => i.state != DownloadState.downloading);
    notifyListeners();
  }

  /// Copies a finished download into the user's Downloads folder.
  /// Returns the new path, or `null` when no folder is available.
  Future<String?> saveCopy(int fileId) async {
    final item = _items[fileId];
    final src = item?.path;
    if (item == null || src == null) return null;
    try {
      final dir = await _downloadsDir();
      if (dir == null) return null;
      await dir.create(recursive: true);
      var target = p.join(
        dir.path,
        item.name.isEmpty ? p.basename(src) : item.name,
      );
      var n = 1;
      while (await File(target).exists()) {
        final base = p.basenameWithoutExtension(item.name);
        target = p.join(dir.path, '$base ($n)${p.extension(item.name)}');
        n++;
      }
      await File(src).copy(target);
      item.savedTo = target;
      notifyListeners();
      return target;
    } on Object {
      return null;
    }
  }

  void _arm() {
    if (_disposed || _timer != null || activeCount == 0) return;
    _timer = Timer(pollEvery, () async {
      _timer = null;
      await _poll();
      _arm();
    });
  }

  Future<void> _poll() async {
    var changed = false;
    for (final item in _items.values.where(
      (i) => i.state == DownloadState.downloading,
    )) {
      try {
        final pr = await gateway.fileProgress(item.fileId);
        if (pr.downloaded != item.downloaded) {
          item.downloaded = pr.downloaded;
          changed = true;
        }
        if (pr.done) {
          item.state = DownloadState.done;
          item.path = pr.path;
          item.downloaded = item.size;
          changed = true;
        }
      } on Object {
        item.state = DownloadState.failed;
        changed = true;
      }
    }
    if (changed && !_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
