import 'dart:async';

import 'package:geolocator/geolocator.dart';

typedef GeoPoint = ({double lat, double lng});

/// The phone's position, only when the user asks for it (Share my location,
/// Live location). Cloudora never reads the position in the background.
abstract interface class LocationProvider {
  /// One reading; null when permission or the location service is off.
  Future<GeoPoint?> current();

  /// Readings while someone listens; empty when not allowed.
  Stream<GeoPoint> watch();
}

class SystemLocationProvider implements LocationProvider {
  const SystemLocationProvider();

  Future<bool> _allowed() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return false;
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) {
        p = await Geolocator.requestPermission();
      }
      return p == LocationPermission.always ||
          p == LocationPermission.whileInUse;
    } on Object {
      return false;
    }
  }

  @override
  Future<GeoPoint?> current() async {
    if (!await _allowed()) return null;
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          timeLimit: Duration(seconds: 20),
        ),
      );
      return (lat: pos.latitude, lng: pos.longitude);
    } on Object {
      return null;
    }
  }

  @override
  Stream<GeoPoint> watch() async* {
    if (!await _allowed()) return;
    yield* Geolocator.getPositionStream(
      locationSettings: const LocationSettings(distanceFilter: 25),
    ).map((p) => (lat: p.latitude, lng: p.longitude));
  }
}
