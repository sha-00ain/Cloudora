import 'dart:async';

import '../../domain/connectivity/connection_monitor.dart';

/// Maps TDLib `updateConnectionState` to [ConnectionStatus].
/// State names: connectionStateWaitingForNetwork, ...ConnectingToProxy,
/// ...Connecting, ...Updating, ...Ready.
ConnectionStatus? connectionStatusOf(Map<String, dynamic> update) {
  if (update['@type'] != 'updateConnectionState') return null;
  final state = update['state'];
  final type = state is Map ? state['@type'] : null;
  return switch (type) {
    'connectionStateReady' => ConnectionStatus.online,
    'connectionStateWaitingForNetwork' => ConnectionStatus.offline,
    'connectionStateConnecting' ||
    'connectionStateConnectingToProxy' ||
    'connectionStateUpdating' => ConnectionStatus.connecting,
    _ => null,
  };
}

class TdlibConnectionMonitor implements ConnectionMonitor {
  TdlibConnectionMonitor(Stream<Map<String, dynamic>> updates) {
    _sub = updates.listen((u) {
      final s = connectionStatusOf(u);
      if (s == null || s == _current) return;
      _current = s;
      _changes.add(s);
    });
  }

  late final StreamSubscription<Map<String, dynamic>> _sub;
  final _changes = StreamController<ConnectionStatus>.broadcast();
  var _current = ConnectionStatus.unknown;

  @override
  ConnectionStatus get current => _current;

  @override
  Stream<ConnectionStatus> get changes => _changes.stream;

  Future<void> dispose() async {
    await _sub.cancel();
    await _changes.close();
  }
}
