import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

/// How long the app may stay in the background before it locks again.
enum AutoLock {
  immediately(0),
  oneMinute(60),
  fiveMinutes(300),
  oneHour(3600);

  const AutoLock(this.seconds);
  final int seconds;
}

/// What is kept for the passcode: a salted hash, never the passcode itself.
final class PasscodeRecord {
  const PasscodeRecord({
    required this.salt,
    required this.hash,
    required this.autoLock,
  });

  factory PasscodeRecord.fromJson(Map<String, dynamic> j) => PasscodeRecord(
    salt: j['salt'] as String,
    hash: j['hash'] as String,
    autoLock: AutoLock.values.firstWhere(
      (a) => a.name == j['autoLock'],
      orElse: () => AutoLock.oneMinute,
    ),
  );

  final String salt;
  final String hash;
  final AutoLock autoLock;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'salt': salt,
    'hash': hash,
    'autoLock': autoLock.name,
  };

  PasscodeRecord withAutoLock(AutoLock a) =>
      PasscodeRecord(salt: salt, hash: hash, autoLock: a);
}

abstract interface class PasscodeStore {
  Future<PasscodeRecord?> read();
  Future<void> write(PasscodeRecord record);
  Future<void> clear();
}

/// App lock with a numeric passcode (4 to 8 digits). It keeps casual
/// onlookers out of the app on this device; it is not protection against
/// someone who can read the device's storage (see docs/SECURITY.md).
class PasscodeService extends ChangeNotifier {
  PasscodeService(
    this._store, {
    DateTime Function()? clock,
    Random? random,
    this.iterations = 20000,
  }) : _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure();

  final PasscodeStore _store;
  final DateTime Function() _clock;
  final Random _random;
  final int iterations;

  PasscodeRecord? _record;
  bool _locked = false;
  DateTime? _backgroundAt;
  int _failures = 0;
  DateTime? _blockedUntil;

  bool get isSet => _record != null;
  bool get locked => _locked && isSet;
  AutoLock get autoLock => _record?.autoLock ?? AutoLock.oneMinute;

  /// How long to wait before the next try, or null.
  Duration? get waitRemaining {
    final until = _blockedUntil;
    if (until == null) return null;
    final left = until.difference(_clock());
    return left.isNegative || left == Duration.zero ? null : left;
  }

  static bool isValidFormat(String pin) =>
      RegExp(r'^\d{4,8}$').hasMatch(pin);

  /// Reads the saved passcode; the app starts locked when there is one.
  Future<void> load() async {
    try {
      _record = await _store.read();
    } on Object {
      _record = null;
    }
    _locked = _record != null;
    notifyListeners();
  }

  List<int> _derive(String pin, List<int> salt) {
    final key = utf8.encode(pin);
    final hmac = Hmac(sha256, salt);
    var h = hmac.convert(key).bytes;
    for (var i = 0; i < iterations; i++) {
      h = hmac.convert([...h, ...key]).bytes;
    }
    return h;
  }

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var d = 0;
    for (var i = 0; i < a.length; i++) {
      d |= a[i] ^ b[i];
    }
    return d == 0;
  }

  /// Sets (or replaces) the passcode. The app stays unlocked.
  Future<void> setPasscode(String pin) async {
    if (!isValidFormat(pin)) throw ArgumentError('passcode must be 4-8 digits');
    final salt = List<int>.generate(16, (_) => _random.nextInt(256));
    final rec = PasscodeRecord(
      salt: base64Encode(salt),
      hash: base64Encode(_derive(pin, salt)),
      autoLock: autoLock,
    );
    await _store.write(rec);
    _record = rec;
    _locked = false;
    _failures = 0;
    _blockedUntil = null;
    notifyListeners();
  }

  /// Checks a passcode. Wrong tries slow down: after every 5th miss the next
  /// try must wait (30 s, then longer).
  Future<bool> verify(String pin) async {
    final rec = _record;
    if (rec == null) return true;
    if (waitRemaining != null) return false;
    final ok = _sameBytes(
      base64Decode(rec.hash),
      _derive(pin, base64Decode(rec.salt)),
    );
    if (ok) {
      _failures = 0;
      _blockedUntil = null;
    } else {
      _failures++;
      if (_failures % 5 == 0) {
        _blockedUntil = _clock().add(Duration(seconds: 30 * (_failures ~/ 5)));
      }
      notifyListeners();
    }
    return ok;
  }

  /// Unlocks the app when [pin] is right.
  Future<bool> unlock(String pin) async {
    final ok = await verify(pin);
    if (ok) {
      _locked = false;
      notifyListeners();
    }
    return ok;
  }

  /// Turns the passcode off (the caller has already verified the old one).
  Future<void> clear() async {
    await _store.clear();
    _record = null;
    _locked = false;
    notifyListeners();
  }

  Future<void> setAutoLock(AutoLock a) async {
    final rec = _record;
    if (rec == null) return;
    final next = rec.withAutoLock(a);
    await _store.write(next);
    _record = next;
    notifyListeners();
  }

  /// The app went to the background.
  void onBackground() {
    if (!isSet || _locked) return;
    _backgroundAt = _clock();
  }

  /// The app came back: lock when it was away long enough.
  void onForeground() {
    final at = _backgroundAt;
    _backgroundAt = null;
    if (!isSet || at == null || _locked) return;
    if (_clock().difference(at).inSeconds >= autoLock.seconds) {
      _locked = true;
      notifyListeners();
    }
  }
}
