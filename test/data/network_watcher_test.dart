import 'package:cloudora/data/io/network_watcher.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Wi-Fi and cable count as unmetered, mobile data and nothing do not',
    () {
      expect(
        ConnectivityNetworkWatcher.isUnmetered([ConnectivityResult.wifi]),
        isTrue,
      );
      expect(
        ConnectivityNetworkWatcher.isUnmetered([ConnectivityResult.ethernet]),
        isTrue,
      );
      expect(
        ConnectivityNetworkWatcher.isUnmetered([
          ConnectivityResult.mobile,
          ConnectivityResult.wifi,
        ]),
        isTrue,
      );
      expect(
        ConnectivityNetworkWatcher.isUnmetered([ConnectivityResult.mobile]),
        isFalse,
      );
      expect(
        ConnectivityNetworkWatcher.isUnmetered([ConnectivityResult.none]),
        isFalse,
      );
      expect(ConnectivityNetworkWatcher.isUnmetered(const []), isFalse);
    },
  );
}
