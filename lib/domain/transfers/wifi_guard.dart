import 'dart:async';

import '../../data/io/network_watcher.dart';
import 'transfer_manager.dart';

/// "Wi-Fi only" switch for transfers: while on, queued transfers wait whenever
/// the device is not on Wi-Fi or cable. Running transfers are not interrupted.
class WifiGuard {
  WifiGuard({required TransferManager manager, required NetworkWatcher watcher})
    : _manager = manager,
      _watcher = watcher;

  final TransferManager _manager;
  final NetworkWatcher _watcher;
  StreamSubscription<bool>? _sub;
  bool _enabled = false;
  bool _unmetered = true;

  bool get enabled => _enabled;

  /// True while transfers are waiting for Wi-Fi.
  bool get waiting => _enabled && !_unmetered;

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    if (value) {
      _unmetered = await _watcher.onUnmetered();
      _sub ??= _watcher.changes.listen((u) {
        _unmetered = u;
        _apply();
      });
    } else {
      await _sub?.cancel();
      _sub = null;
    }
    _apply();
  }

  void _apply() => _manager.networkHold = waiting;

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    _manager.networkHold = false;
  }
}
