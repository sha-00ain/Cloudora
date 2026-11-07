import 'dart:async';

/// Lets the chat hand local files to the Drive ("Save to Drive"). The Files
/// tab listens and uploads them into the "From chat" folder.
class DriveInbox {
  final _controller = StreamController<List<String>>.broadcast();

  /// Whether the Drive is currently listening.
  bool get hasListener => _controller.hasListener;

  Stream<List<String>> get incoming => _controller.stream;

  void add(List<String> paths) {
    if (paths.isNotEmpty) _controller.add(paths);
  }
}
