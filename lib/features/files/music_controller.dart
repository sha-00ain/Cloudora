import 'package:flutter/foundation.dart';

import '../../domain/index/index_models.dart';
import '../../domain/media/playlist_queue.dart';
import '../../domain/preview/file_preview_service.dart';

/// Drives the music player page: opens one track at a time and moves through
/// a [PlaylistQueue].
class MusicController extends ChangeNotifier {
  MusicController({
    required List<FileRecord> tracks,
    required this.open,
    int start = 0,
    PlaylistQueue? queue,
  }) : assert(tracks.isNotEmpty),
       _byId = {for (final t in tracks) t.id: t},
       queue =
           queue ??
           PlaylistQueue([for (final t in tracks) t.id], start: start);

  /// Opens a track for playback (normally `FilesController.openPreview`).
  final Future<FilePreview?> Function(FileRecord) open;
  final PlaylistQueue queue;
  final Map<String, FileRecord> _byId;

  FilePreview? _preview;
  var _loading = false;
  var _failed = false;
  var _ticket = 0;
  var _disposed = false;

  FileRecord get current => _byId[queue.current]!;
  List<FileRecord> get tracks => [for (final id in queue.ids) _byId[id]!];
  bool get loading => _loading;
  bool get failed => _failed;

  /// Where the player should read the current track from; null while loading.
  String? get source => _preview?.streamUrl ?? _preview?.path;

  Future<void> start() => _load();

  Future<void> playTrack(String id) async {
    if (!queue.jumpTo(id)) return;
    await _load();
  }

  Future<void> next() async {
    final id = queue.next();
    if (id != null) await _load();
  }

  Future<void> previous() async {
    queue.previous();
    await _load();
  }

  /// The player reports the track ended.
  Future<void> onCompleted() async {
    final id = queue.next(auto: true);
    if (id != null) await _load();
  }

  void toggleShuffle() {
    queue.setShuffle(!queue.shuffle);
    _notify();
  }

  void cycleRepeat() {
    queue.repeat = PlaylistRepeat.values[(queue.repeat.index + 1) % 3];
    _notify();
  }

  Future<void> _load() async {
    final ticket = ++_ticket;
    final old = _preview;
    _preview = null;
    _loading = true;
    _failed = false;
    _notify();
    await old?.release();
    FilePreview? p;
    try {
      p = await open(current);
    } on Object {
      p = null;
    }
    if (ticket != _ticket || _disposed) {
      // The user moved on while this track was loading.
      await p?.release();
      return;
    }
    _preview = p;
    _loading = false;
    _failed = p == null || (p.streamUrl == null && p.path == null);
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    final p = _preview;
    _preview = null;
    p?.release();
    super.dispose();
  }
}
