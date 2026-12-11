import 'dart:async';

import '../connectivity/connection_monitor.dart';
import 'security_gateway.dart';

/// When Telegram stays on "connecting" for [wait], turns on the next saved
/// proxy (wrapping around), so a blocked proxy is replaced without the user.
class ProxyAutoSwitcher {
  ProxyAutoSwitcher({
    required this.monitor,
    required this.gateway,
    required this.enabled,
    this.wait = const Duration(seconds: 25),
  });

  final ConnectionMonitor monitor;
  final SecurityGateway gateway;
  final bool Function() enabled;
  final Duration wait;

  StreamSubscription<ConnectionStatus>? _sub;
  Timer? _timer;
  var _disposed = false;

  void start() {
    _sub = monitor.changes.listen(_on);
    _on(monitor.current);
  }

  void _on(ConnectionStatus status) {
    _timer?.cancel();
    if (status == ConnectionStatus.connecting && enabled()) {
      _timer = Timer(wait, () => unawaited(_switch()));
    }
  }

  Future<void> _switch() async {
    if (_disposed || !enabled()) return;
    try {
      final list = await gateway.proxies();
      if (list.length < 2) return;
      final current = list.indexWhere((p) => p.enabled);
      final next = list[(current + 1) % list.length];
      await gateway.enableProxy(next.id);
    } on Object {
      // Try again on the next status change.
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(_sub?.cancel());
  }
}
