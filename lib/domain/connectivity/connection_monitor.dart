/// What the app knows about its link to Telegram.
enum ConnectionStatus {
  /// No update seen yet; the UI shows nothing special.
  unknown,
  online,

  /// Reaching Telegram (connecting, updating, via proxy).
  connecting,

  /// Waiting for a network connection.
  offline,
}

abstract interface class ConnectionMonitor {
  ConnectionStatus get current;
  Stream<ConnectionStatus> get changes;
}
