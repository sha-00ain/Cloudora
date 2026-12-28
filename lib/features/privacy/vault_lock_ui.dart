import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../domain/security/vault_lock.dart';
import '../../l10n/app_localizations.dart';
import '../security/pattern_pad.dart';
import '../security/pin_pad.dart';
import '../settings/settings_controller.dart';

/// The Vault's own lock (PIN or pattern, plus fingerprint), kept in the
/// on-device settings as a salted hash.
class VaultLockConfig {
  VaultLockConfig(this.settings, {this.prefix = 'vault.lock'});

  final SettingsController settings;

  /// Preference name prefix, so other screens (parental control) can keep
  /// their own PIN with the same code.
  final String prefix;

  VaultLockKind get kind => switch (settings.text('$prefix.kind')) {
    'pin' => VaultLockKind.pin,
    'pattern' => VaultLockKind.pattern,
    _ => VaultLockKind.none,
  };

  /// Fingerprint / face may open the Vault instead of the PIN or pattern.
  bool get biometric => settings.flag('$prefix.bio');

  bool verify(String secret) {
    final salt = settings.text('$prefix.salt');
    final hash = settings.text('$prefix.hash');
    if (salt.isEmpty || hash.isEmpty) return false;
    return VaultLock.matches(secret, salt, hash);
  }

  void set(VaultLockKind kind, String secret) {
    final salt = VaultLock.newSalt();
    settings
      ..setPref('$prefix.salt', salt)
      ..setPref('$prefix.hash', VaultLock.hash(secret, salt))
      ..setPref('$prefix.kind', kind.name);
  }

  void setBiometric(bool on) => settings.setPref('$prefix.bio', on);

  void clear() => settings.resetPrefs(prefix);
}

/// Full-screen unlock for the Vault: pattern or PIN, and fingerprint when the
/// person switched it on. Pops `true` once it is unlocked.
class VaultUnlockPage extends StatefulWidget {
  const VaultUnlockPage({required this.lock, super.key});

  final VaultLockConfig lock;

  @override
  State<VaultUnlockPage> createState() => _VaultUnlockPageState();
}

class _VaultUnlockPageState extends State<VaultUnlockPage> {
  var _pin = '';
  var _wrong = false;
  var _fails = 0;
  DateTime? _blockedUntil;

  bool get _blocked {
    final until = _blockedUntil;
    return until != null && until.isAfter(DateTime.now());
  }

  bool get _canUseBiometric {
    final passcode = AppScope.maybeOf(context)?.passcode;
    return widget.lock.biometric && (passcode?.biometricSupported ?? false);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _canUseBiometric) _fingerprint();
    });
  }

  Future<void> _fingerprint() async {
    final passcode = AppScope.maybeOf(context)?.passcode;
    final reason = AppLocalizations.of(context).vaultTitle;
    final ok = await passcode?.confirmOwner(reason: reason) ?? false;
    if (ok && mounted) Navigator.pop(context, true);
  }

  void _check(String secret) {
    if (_blocked) return;
    if (widget.lock.verify(secret)) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _wrong = true;
      _pin = '';
      _fails++;
      if (_fails % 5 == 0) {
        _blockedUntil = DateTime.now().add(const Duration(seconds: 30));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final pattern = widget.lock.kind == VaultLockKind.pattern;
    return Scaffold(
      appBar: AppBar(title: Text(l.vaultTitle)),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Gaps.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.lock_outline,
                size: 40,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: Gaps.sm),
              Text(
                pattern ? l.vaultDrawPattern : l.vaultEnterPasscode,
                style: theme.textTheme.titleMedium,
              ),
              SizedBox(
                height: 28,
                child: Center(
                  child: Text(
                    _blocked
                        ? l.vaultTooManyTries
                        : _wrong
                        ? l.vaultWrongPasscode
                        : '',
                    key: const Key('vault-unlock-error'),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              ),
              const SizedBox(height: Gaps.md),
              if (pattern)
                PatternPad(
                  error: _wrong,
                  onComplete: (dots) => _check(VaultLock.patternSecret(dots)),
                )
              else
                PinPad(
                  value: _pin,
                  onChanged: (v) => setState(() {
                    _pin = v;
                    _wrong = false;
                  }),
                  onSubmit: () => _check(_pin),
                ),
              if (_canUseBiometric) ...[
                const SizedBox(height: Gaps.lg),
                TextButton.icon(
                  key: const Key('vault-fingerprint'),
                  onPressed: _fingerprint,
                  icon: const Icon(Icons.fingerprint),
                  label: Text(l.vaultUseFingerprint),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks for a new PIN or pattern twice. Returns the secret, or null.
class VaultNewSecretDialog extends StatefulWidget {
  const VaultNewSecretDialog({required this.pattern, super.key});

  final bool pattern;

  @override
  State<VaultNewSecretDialog> createState() => _VaultNewSecretDialogState();
}

class _VaultNewSecretDialogState extends State<VaultNewSecretDialog> {
  var _pin = '';
  String? _first;
  String? _message;

  void _accept(String secret, AppLocalizations l) {
    final first = _first;
    if (first == null) {
      setState(() {
        _first = secret;
        _pin = '';
        _message = null;
      });
    } else if (first == secret) {
      Navigator.pop(context, secret);
    } else {
      setState(() {
        _first = null;
        _pin = '';
        _message = l.vaultLockMismatch;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final confirming = _first != null;
    final prompt = widget.pattern
        ? (confirming ? l.vaultConfirmPattern : l.vaultDrawPattern)
        : (confirming ? l.vaultConfirmPin : l.vaultEnterNewPin);
    return AlertDialog(
      title: Text(prompt),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 24,
              child: Text(
                _message ?? '',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
            if (widget.pattern)
              PatternPad(
                size: 220,
                onComplete: (dots) {
                  if (!VaultLock.validPattern(dots)) {
                    setState(() => _message = l.vaultPatternShort);
                    return;
                  }
                  _accept(VaultLock.patternSecret(dots), l);
                },
              )
            else
              PinPad(
                value: _pin,
                onChanged: (v) => setState(() {
                  _pin = v;
                  _message = null;
                }),
                onSubmit: () {
                  if (!VaultLock.validPin(_pin)) {
                    setState(() => _message = l.vaultPinShort);
                    return;
                  }
                  _accept(_pin, l);
                },
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
      ],
    );
  }
}
