import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

/// Tells whether the device is on an unmetered-looking connection (Wi-Fi or
/// cable). It is a best guess: Android cannot always say if a Wi-Fi hotspot is
/// metered, and a VPN hides the real network.
abstract interface class NetworkWatcher {
  Future<bool> onUnmetered();
  Stream<bool> get changes;
}

class ConnectivityNetworkWatcher implements NetworkWatcher {
  ConnectivityNetworkWatcher([Connectivity? connectivity])
    : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  static bool isUnmetered(List<ConnectivityResult> r) =>
      r.contains(ConnectivityResult.wifi) ||
      r.contains(ConnectivityResult.ethernet);

  @override
  Future<bool> onUnmetered() async {
    try {
      return isUnmetered(await _connectivity.checkConnectivity());
    } on Object {
      return true; // cannot tell: do not block the user's transfers
    }
  }

  @override
  Stream<bool> get changes =>
      _connectivity.onConnectivityChanged.map(isUnmetered);
}
