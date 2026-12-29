import '../../data/io/biometric_auth.dart';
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
    this.decoySalt,
    this.decoyHash,
    this.hiddenChats = const [],
    this.biometric = false,
  });

  factory PasscodeRecord.fromJson(Map<String, dynamic> j) => PasscodeRecord(
    salt: j['salt'] as String,
    hash: j['hash'] as String,
    autoLock: AutoLock.values.firstWhere(
      (a) => a.name == j['autoLock'],
      orElse: () => AutoLock.oneMinute,
    ),
    decoySalt: j['decoySalt'] as String?,
    decoyHash: j['decoyHash'] as String?,
    hiddenChats: [
      for (final id in (j['hiddenChats'] as List<dynamic>? ?? const []))
        if (id is int) id,
    ],
    biometric: j['biometric'] == true,
  );

  final String salt;
  final String hash;
  final AutoLock autoLock;

  /// Second passcode that opens the app in "decoy" mode (hidden chats stay
  /// hidden and cannot be revealed). Salted hash, like the main one.
  final String? decoySalt;
  final String? decoyHash;

  /// Chats kept out of the chat list until the passcode reveals them.
  final List<int> hiddenChats;

  /// The user allowed fingerprint / face unlock for the real passcode.
  final bool biometric;

  bool get hasDecoy => decoySalt != null && decoyHash != null;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'salt': salt,
    'hash': hash,
    'autoLock': autoLock.name,
    if (hasDecoy) 'decoySalt': decoySalt,
    if (hasDecoy) 'decoyHash': decoyHash,
    if (hiddenChats.isNotEmpty) 'hiddenChats': hiddenChats,
    if (biometric) 'biometric': true,
  };

  PasscodeRecord copyWith({
    String? salt,
    String? hash,
    AutoLock? autoLock,
    List<int>? hiddenChats,
    String? decoySalt,
    String? decoyHash,
    bool clearDecoy = false,
    bool? biometric,
  }) => PasscodeRecord(
    salt: salt ?? this.salt,
    hash: hash ?? this.hash,
    autoLock: autoLock ?? this.autoLock,
    decoySalt: clearDecoy ? null : decoySalt ?? this.decoySalt,
    decoyHash: clearDecoy ? null : decoyHash ?? this.decoyHash,
    hiddenChats: hiddenChats ?? this.hiddenChats,
    biometric: biometric ?? this.biometric,
  );

  PasscodeRecord withAutoLock(AutoLock a) => copyWith(autoLock: a);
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
    BiometricAuth? biometric,
  }) : _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure(),
       _bio = biometric;

  final PasscodeStore _store;
  final DateTime Function() _clock;
  final Random _random;
  final int iterations;
  final BiometricAuth? _bio;
  bool _bioSupported = false;

  PasscodeRecord? _record;
  bool _locked = false;
  DateTime? _backgroundAt;
  int _failures = 0;
  DateTime? _blockedUntil;
  bool _decoyMode = false;
  bool _revealed = false;

  /// The phone can check a fingerprint / face (probed at load).
  bool get biometricSupported => _bioSupported;

  /// Biometric unlock is switched on and usable.
  bool get biometricEnabled => (_record?.biometric ?? false) && _bioSupported;

  /// Asks the phone's fingerprint / face check without touching the app lock
  /// (used by the Vault). False when cancelled or not available.
  Future<bool> confirmOwner({String reason = 'Cloudora'}) async {
    final bio = _bio;
    if (bio == null || !_bioSupported) return false;
    return bio.authenticate(reason);
  }

  /// Turns biometric unlock on (after the phone confirms it is the owner) or off.
  Future<bool> setBiometric(bool on, {String reason = 'Cloudora'}) async {
    final rec = _record;
    final bio = _bio;
    if (rec == null) return false;
    if (on) {
      if (bio == null || !_bioSupported) return false;
      if (!await bio.authenticate(reason)) return false;
    }
    final next = rec.copyWith(biometric: on);
    await _store.write(next);
    _record = next;
    notifyListeners();
    return true;
  }

  /// Opens the app with the phone's biometric check. Always opens the real
  /// (not the decoy) mode and is refused while wrong-passcode lock-out runs.
  Future<bool> unlockWithBiometric({String reason = 'Cloudora'}) async {
    final bio = _bio;
    if (!biometricEnabled || bio == null || waitRemaining != null || !locked) {
      return false;
    }
    if (!await bio.authenticate(reason)) return false;
    _failures = 0;
    _blockedUntil = null;
    _locked = false;
    _decoyMode = false;
    notifyListeners();
    return true;
  }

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

  static bool isValidFormat(String pin) => RegExp(r'^\d{4,8}$').hasMatch(pin);

  /// Reads the saved passcode; the app starts locked when there is one.
  Future<void> load() async {
    try {
      _bioSupported = await _bio?.available() ?? false;
    } on Object {
      _bioSupported = false;
    }
    try {
      _record = await _store.read();
    } on Object {
      _record = null;
    }
    _locked = _record != null;
    _decoyMode = false;
    _revealed = false;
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
    final old = _record;
    var rec =
        (old ??
                const PasscodeRecord(
                  salt: '',
                  hash: '',
                  autoLock: AutoLock.oneMinute,
                ))
            .copyWith(
              salt: base64Encode(salt),
              hash: base64Encode(_derive(pin, salt)),
              autoLock: autoLock,
            );
    if (rec.hasDecoy && _matchesDecoy(rec, pin)) {
      // Both passcodes must differ, so the old decoy goes.
      rec = rec.copyWith(clearDecoy: true);
    }
    await _store.write(rec);
    _record = rec;
    _locked = false;
    _decoyMode = false;
    _revealed = false;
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

  bool _matchesDecoy(PasscodeRecord rec, String pin) =>
      rec.hasDecoy &&
      _sameBytes(
        base64Decode(rec.decoyHash!),
        _derive(pin, base64Decode(rec.decoySalt!)),
      );

  /// Unlocks the app when [pin] is the passcode or the decoy passcode. The
  /// decoy opens the app in [inDecoyMode].
  Future<bool> unlock(String pin) async {
    final rec = _record;
    if (rec != null && waitRemaining == null && _matchesDecoy(rec, pin)) {
      _failures = 0;
      _blockedUntil = null;
      _locked = false;
      _decoyMode = true;
      _revealed = false;
      notifyListeners();
      return true;
    }
    final ok = await verify(pin);
    if (ok) {
      _locked = false;
      _decoyMode = false;
      notifyListeners();
    }
    return ok;
  }

  /// Locks the app right now (panic lock).
  void lock() {
    if (!isSet) return;
    _locked = true;
    _decoyMode = false;
    _revealed = false;
    _backgroundAt = null;
    notifyListeners();
  }

  // ------------------------------------------------------------- decoy

  bool get hasDecoy => _record?.hasDecoy ?? false;

  /// The app was opened with the decoy passcode.
  bool get inDecoyMode => _decoyMode && isSet;

  /// Sets the decoy passcode. It must differ from the main passcode.
  Future<void> setDecoy(String pin) async {
    final rec = _record;
    if (rec == null) throw StateError('set a passcode first');
    if (!isValidFormat(pin)) throw ArgumentError('passcode must be 4-8 digits');
    if (_sameBytes(
      base64Decode(rec.hash),
      _derive(pin, base64Decode(rec.salt)),
    )) {
      throw ArgumentError('the decoy passcode must differ from the passcode');
    }
    final salt = List<int>.generate(16, (_) => _random.nextInt(256));
    await _save(
      rec.copyWith(
        decoySalt: base64Encode(salt),
        decoyHash: base64Encode(_derive(pin, salt)),
      ),
    );
  }

  Future<void> clearDecoy() async {
    final rec = _record;
    if (rec == null || !rec.hasDecoy) return;
    await _save(rec.copyWith(clearDecoy: true));
  }

  Future<void> _save(PasscodeRecord rec) async {
    await _store.write(rec);
    _record = rec;
    notifyListeners();
  }

  // ------------------------------------------------------- hidden chats

  /// Chats the user hid behind the passcode.
  Set<int> get hiddenChatIds => {...?_record?.hiddenChats};

  bool get hiddenRevealed => _revealed && !inDecoyMode;

  /// True when the chat must not appear in the chat list right now.
  bool isConcealed(int chatId) =>
      (_record?.hiddenChats.contains(chatId) ?? false) && !hiddenRevealed;

  Future<void> hideChat(int chatId) async {
    final rec = _record;
    if (rec == null) throw StateError('set a passcode first');
    if (rec.hiddenChats.contains(chatId)) return;
    await _save(rec.copyWith(hiddenChats: [...rec.hiddenChats, chatId]));
  }

  Future<void> unhideChat(int chatId) async {
    final rec = _record;
    if (rec == null || !rec.hiddenChats.contains(chatId)) return;
    await _save(
      rec.copyWith(
        hiddenChats: [
          for (final id in rec.hiddenChats)
            if (id != chatId) id,
        ],
      ),
    );
  }

  /// Shows hidden chats until the next lock, when [pin] is the passcode.
  /// Never works in decoy mode.
  Future<bool> revealHidden(String pin) async {
    if (inDecoyMode) return false;
    if (!await verify(pin)) return false;
    _revealed = true;
    notifyListeners();
    return true;
  }

  void concealHidden() {
    if (!_revealed) return;
    _revealed = false;
    notifyListeners();
  }

  /// Turns the passcode off (the caller has already verified the old one).
  Future<void> clear() async {
    await _store.clear();
    _record = null;
    _locked = false;
    _decoyMode = false;
    _revealed = false;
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
      _decoyMode = false;
      _revealed = false;
      notifyListeners();
    }
  }
}
