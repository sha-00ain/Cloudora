import '../index/index_models.dart';

/// One file being served for playback while it is still downloading.
abstract interface class MediaStream {
  /// A local URL a media player can open. Supports byte ranges (seeking).
  String get url;

  /// Stops serving and frees Telegram's cached copy.
  Future<void> close();
}

/// Lets a player start before the whole file has arrived (like Google Drive
/// or Telegram do). Implemented over TDLib in integrations/.
abstract interface class MediaStreamer {
  Future<MediaStream> open(FileRecord file);
}
