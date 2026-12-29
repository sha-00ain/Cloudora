
import 'package:flutter/foundation.dart';

import '../../domain/privacy/privacy_gateway.dart';

enum PrivacyLoad { loading, ready, failed }

/// Loads and saves Telegram's privacy settings. A change is shown at once and
/// rolled back if Telegram refuses it.
class PrivacyController extends ChangeNotifier {
  PrivacyController(this._gateway);

  final PrivacyGateway _gateway;
  final Map<PrivacyKey, PrivacyAudience> _values = {};
  PrivacyLoad load = PrivacyLoad.loading;
  bool saveFailed = false;
  bool _disposed = false;

  PrivacyAudience? valueOf(PrivacyKey key) => _values[key];

  Future<void> refresh() async {
    load = PrivacyLoad.loading;
    saveFailed = false;
    _notify();
    try {
      final results = await Future.wait([
        for (final k in PrivacyKey.values) _gateway.read(k),
      ]);
      for (var i = 0; i < PrivacyKey.values.length; i++) {
        _values[PrivacyKey.values[i]] = results[i];
      }
      load = PrivacyLoad.ready;
    } on Object {
      load = PrivacyLoad.failed;
    }
    _notify();
  }

  Future<void> set(PrivacyKey key, PrivacyAudience audience) async {
    final previous = _values[key];
    if (previous == audience) return;
    saveFailed = false;
    _values[key] = audience;
    _notify();
    try {
      await _gateway.write(key, audience);
    } on Object {
      if (previous != null) _values[key] = previous;
      saveFailed = true;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
