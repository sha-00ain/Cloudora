import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:sensors_plus/sensors_plus.dart';

import '../../data/io/biometric_auth.dart';
import '../../integrations/telegram/session_key_store.dart';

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
}
