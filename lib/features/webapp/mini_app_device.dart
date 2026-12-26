import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sensors_plus/sensors_plus.dart';
import 'package:window_manager/window_manager.dart';

import '../../data/io/biometric_auth.dart';
import '../../data/io/download_directory.dart';
import '../../integrations/telegram/session_key_store.dart';

/// One reading of the phone's position.
final class DeviceFix {
  const DeviceFix({
    required this.latitude,
    required this.longitude,
    this.altitude,
    this.course,
    this.speed,
    this.horizontalAccuracy,
    this.verticalAccuracy,
    this.courseAccuracy,
    this.speedAccuracy,
  });

  final double latitude;
  final double longitude;
  final double? altitude;
  final double? course;
  final double? speed;
  final double? horizontalAccuracy;
  final double? verticalAccuracy;
  final double? courseAccuracy;
  final double? speedAccuracy;
}

/// What a mini app may ask of the phone: secret storage, the fingerprint
/// check and motion sensors. A seam so tests do not need platform plugins.
abstract interface class MiniAppDevice {
  SecretStore get secrets;
  BiometricAuth get biometrics;

  /// x, y, z in m/s²; null when this device has no such sensor support.
  Stream<List<double>>? accelerometer(Duration every);

  /// x, y, z in rad/s.
  Stream<List<double>>? gyroscope(Duration every);

  /// alpha, beta, gamma in radians (alpha is not available: always 0).
  Stream<List<double>>? orientation(Duration every);

  /// The phone can give a position (location service on, not blocked).
  Future<bool> locationAvailable();

  /// Asks the OS for the position; null when refused or not possible.
  Future<DeviceFix?> location();

  /// Opens the phone's location / app permission settings.
  Future<void> openLocationSettings();

  /// Whether the page may take the whole screen.
  bool get canFullscreen;

  /// Hides the system bars (phone) or fills the screen (Windows).
  Future<void> setFullscreen({required bool on});

  /// Locks the screen to portrait or landscape, or frees it. Phones only.
  Future<void> lockOrientation({required bool locked, required bool landscape});

  /// Downloads [url] (https) to the Downloads folder, or to a temporary
  /// folder when [temp]. Returns the saved path, or null on failure.
  Future<String?> download(Uri url, String fileName, {bool temp = false});
}

final class SystemMiniAppDevice implements MiniAppDevice {
  SystemMiniAppDevice({SecretStore? secrets, BiometricAuth? biometrics})
    : secrets = secrets ?? PlatformSecretStore(),
      biometrics = biometrics ?? SystemBiometricAuth();

  @override
  final SecretStore secrets;
  @override
  final BiometricAuth biometrics;

  static bool get _hasSensors => Platform.isAndroid || Platform.isIOS;

  @override
  Stream<List<double>>? accelerometer(Duration every) => _hasSensors
      ? accelerometerEventStream(
          samplingPeriod: every,
        ).map((e) => [e.x, e.y, e.z])
      : null;

  @override
  Stream<List<double>>? gyroscope(Duration every) => _hasSensors
      ? gyroscopeEventStream(samplingPeriod: every).map((e) => [e.x, e.y, e.z])
      : null;

  @override
  Stream<List<double>>? orientation(Duration every) => _hasSensors
      ? accelerometerEventStream(samplingPeriod: every).map((e) {
          // tilt from gravity only (no compass): enough for levels and games.
          final beta = math.atan2(e.y, e.z);
          final gamma = math.atan2(-e.x, math.sqrt(e.y * e.y + e.z * e.z));
          return [0.0, beta, gamma];
        })
      : null;

  @override
  Future<bool> locationAvailable() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return false;
      return await Geolocator.checkPermission() !=
          LocationPermission.deniedForever;
    } on Object {
      return false;
    }
  }

  @override
  Future<DeviceFix?> location() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return null;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      return DeviceFix(
        latitude: pos.latitude,
        longitude: pos.longitude,
        altitude: pos.altitude,
        course: pos.heading,
        speed: pos.speed,
        horizontalAccuracy: pos.accuracy,
        verticalAccuracy: pos.altitudeAccuracy,
        courseAccuracy: pos.headingAccuracy,
        speedAccuracy: pos.speedAccuracy,
      );
    } on Object {
      return null;
    }
  }

  @override
  Future<void> openLocationSettings() async {
    try {
      if (!await Geolocator.openAppSettings()) {
        await Geolocator.openLocationSettings();
      }
    } on Object {
      // nothing to open on this platform
    }
  }

  @override
  Future<String?> download(
    Uri url,
    String fileName, {
    bool temp = false,
  }) async {
    if (url.scheme != 'https') return null;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final dir = temp
          ? await Directory.systemTemp.createTemp('cloudora_mini')
          : Directory(await defaultDownloadDirectory());
      final safe = p
          .basename(fileName)
          .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_');
      final name = safe.isEmpty || safe == '.' || safe == '..'
          ? 'download'
          : safe;
      var target = File(p.join(dir.path, name));
      for (var i = 1; await target.exists(); i++) {
        target = File(
          p.join(
            dir.path,
            '${p.basenameWithoutExtension(name)} ($i)${p.extension(name)}',
          ),
        );
      }
      final req = await client.getUrl(url);
      final res = await req.close();
      if (res.statusCode != 200) {
        await res.drain<void>();
        return null;
      }
      final sink = target.openWrite();
      try {
        await res.pipe(sink);
      } on Object {
        await target.delete().catchError((Object _) => target);
        return null;
      }
      return target.path;
    } on Object {
      return null;
    } finally {
      client.close();
    }
  }

  @override
  bool get canFullscreen =>
      Platform.isAndroid || Platform.isIOS || Platform.isWindows;

  @override
  Future<void> setFullscreen({required bool on}) async {
    try {
      if (Platform.isWindows) {
        await windowManager.setFullScreen(on);
      } else {
        await SystemChrome.setEnabledSystemUIMode(
          on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
        );
      }
    } on Object {
      // not possible here: the page simply stays windowed
    }
  }

  @override
  Future<void> lockOrientation({
    required bool locked,
    required bool landscape,
  }) async {
    if (!_hasSensors) return;
    try {
      await SystemChrome.setPreferredOrientations(
        !locked
            ? const <DeviceOrientation>[]
            : landscape
            ? const [
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ]
            : const [DeviceOrientation.portraitUp],
      );
    } on Object {
      // keep the current orientation
    }
  }
}
