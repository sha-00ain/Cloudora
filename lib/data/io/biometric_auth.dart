import 'package:local_auth/local_auth.dart';

/// Fingerprint / face check done by the operating system. Cloudora never sees
/// biometric data; it only learns "yes" or "no".
abstract interface class BiometricAuth {
  /// A biometric is enrolled and the phone can check it.
  Future<bool> available();

  /// Shows the system prompt; false when cancelled, failed or unavailable.
  Future<bool> authenticate(String reason);
}

class SystemBiometricAuth implements BiometricAuth {
  SystemBiometricAuth([LocalAuthentication? auth])
    : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  @override
  Future<bool> available() async {
    try {
      if (!await _auth.isDeviceSupported()) return false;
      final kinds = await _auth.getAvailableBiometrics();
      return kinds.isNotEmpty;
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );
    } on Object {
      return false;
    }
  }
}
