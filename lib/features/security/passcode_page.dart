import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../domain/security/passcode_service.dart';
import '../../l10n/app_localizations.dart';
import '../settings/settings_widgets.dart';
import 'pin_pad.dart';

/// Turn the passcode on or off, change it, and pick the auto-lock time.
class PasscodePage extends StatelessWidget {
  const PasscodePage({required this.service, super.key});

  final PasscodeService service;

  String _label(AppLocalizations l, AutoLock a) => switch (a) {
    AutoLock.immediately => l.passcodeNow,
    AutoLock.oneMinute => l.passcode1m,
    AutoLock.fiveMinutes => l.passcode5m,
    AutoLock.oneHour => l.passcode1h,
  };

  Future<void> _enterNew(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _PinEntryPage(service: service, mode: _Mode.create),
      ),
    );
  }

  Future<void> _verifyThen(BuildContext context, _Mode mode) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _PinEntryPage(service: service, mode: mode),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) => SettingsSubPage(
        title: l.passcodeTitle,
        children: [
          Padding(
            padding: const EdgeInsets.all(Gaps.sm),
            child: Text(l.passcodeIntro),
          ),
          SettingsGroup(
            children: [
              if (!service.isSet)
                ListTile(
                  key: const Key('passcode-on'),
                  leading: const Icon(Icons.lock_outline),
                  title: Text(l.passcodeTurnOn),
                  onTap: () => _enterNew(context),
                )
              else ...[
                ListTile(
                  key: const Key('passcode-change'),
                  leading: const Icon(Icons.password),
                  title: Text(l.passcodeChange),
                  onTap: () => _verifyThen(context, _Mode.change),
                ),
                ListTile(
                  key: const Key('passcode-lock-now'),
                  leading: const Icon(Icons.lock_clock_outlined),
                  title: Text(l.passcodeLockNow),
                  subtitle: Text(l.passcodeLockNowNote),
                  onTap: () {
                    Navigator.of(context).popUntil((r) => r.isFirst);
                    service.lock();
                  },
                ),
                if (!service.inDecoyMode) ...[
                  ListTile(
                    key: const Key('passcode-decoy'),
                    leading: const Icon(Icons.visibility_off_outlined),
                    title: Text(
                      service.hasDecoy
                          ? l.passcodeDecoyChange
                          : l.passcodeDecoySet,
                    ),
                    subtitle: Text(l.passcodeDecoyNote),
                    onTap: () => _verifyThen(context, _Mode.decoy),
                  ),
                  if (service.hasDecoy)
                    ListTile(
                      key: const Key('passcode-decoy-off'),
                      leading: const Icon(Icons.visibility_outlined),
                      title: Text(l.passcodeDecoyOff),
                      onTap: () => _verifyThen(context, _Mode.decoyOff),
                    ),
                ],
                ListTile(
                  key: const Key('passcode-off'),
                  leading: const Icon(Icons.lock_open_outlined),
                  title: Text(l.passcodeTurnOff),
                  onTap: () => _verifyThen(context, _Mode.remove),
                ),
              ],
            ],
          ),
          if (service.isSet && service.biometricSupported)
            SettingsGroup(
              title: l.biometricTitle,
              children: [
                SwitchListTile(
                  key: const Key('passcode-biometric'),
                  secondary: const Icon(Icons.fingerprint),
                  title: Text(l.biometricUse),
                  subtitle: Text(l.biometricNote),
                  value: service.biometricEnabled,
                  onChanged: (v) async {
                    final messenger = ScaffoldMessenger.of(context);
                    final failed = l.biometricFailed;
                    if (!await service.setBiometric(
                      v,
                      reason: l.biometricReason,
                    )) {
                      messenger.showSnackBar(SnackBar(content: Text(failed)));
                    }
                  },
                ),
              ],
            ),
          if (service.isSet)
            SettingsGroup(
              title: l.passcodeAutoLock,
              children: [
                for (final a in AutoLock.values)
                  ListTile(
                    key: Key('autolock-${a.name}'),
                    title: Text(_label(l, a)),
                    trailing: a == service.autoLock
                        ? const Icon(Icons.check)
                        : null,
                    onTap: () => service.setAutoLock(a),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

enum _Mode { create, change, remove, decoy, decoyOff }

class _PinEntryPage extends StatefulWidget {
  const _PinEntryPage({required this.service, required this.mode});

  final PasscodeService service;
  final _Mode mode;

  @override
  State<_PinEntryPage> createState() => _PinEntryPageState();
}

enum _Step { current, fresh, repeat }

class _PinEntryPageState extends State<_PinEntryPage> {
  late _Step _step = widget.mode == _Mode.create ? _Step.fresh : _Step.current;
  String _pin = '';
  String _first = '';
  String? _error;

  Future<void> _submit() async {
    final l = AppLocalizations.of(context);
    final navigator = Navigator.of(context);
    switch (_step) {
      case _Step.current:
        final ok = await widget.service.verify(_pin);
        if (!mounted) return;
        if (!ok) {
          final wait = widget.service.waitRemaining;
          setState(() {
            _error = wait != null
                ? l.passcodeWait(wait.inSeconds + 1)
                : l.passcodeWrong;
            _pin = '';
          });
          return;
        }
        if (widget.mode == _Mode.remove) {
          await widget.service.clear();
          if (mounted) navigator.pop();
          return;
        }
        if (widget.mode == _Mode.decoyOff) {
          await widget.service.clearDecoy();
          if (mounted) navigator.pop();
          return;
        }
        setState(() {
          _step = _Step.fresh;
          _pin = '';
          _error = null;
        });
      case _Step.fresh:
        if (!PasscodeService.isValidFormat(_pin)) {
          setState(() {
            _error = l.passcodeTooShort;
            _pin = '';
          });
          return;
        }
        setState(() {
          _first = _pin;
          _pin = '';
          _error = null;
          _step = _Step.repeat;
        });
      case _Step.repeat:
        if (_pin != _first) {
          setState(() {
            _error = l.passcodeMismatch;
            _pin = '';
            _first = '';
            _step = _Step.fresh;
          });
          return;
        }
        if (widget.mode == _Mode.decoy) {
          try {
            await widget.service.setDecoy(_pin);
          } on ArgumentError {
            if (!mounted) return;
            setState(() {
              _error = l.passcodeDecoySame;
              _pin = '';
              _first = '';
              _step = _Step.fresh;
            });
            return;
          }
        } else {
          await widget.service.setPasscode(_pin);
        }
        if (mounted) navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final prompt = switch (_step) {
      _Step.current => l.passcodeCurrent,
      _Step.fresh => l.passcodeNew,
      _Step.repeat => l.passcodeConfirm,
    };
    return Scaffold(
      appBar: AppBar(title: Text(l.passcodeTitle)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Gaps.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  prompt,
                  key: const Key('pin-prompt'),
                  style: theme.textTheme.titleMedium,
                ),
                SizedBox(
                  height: 32,
                  child: _error == null
                      ? null
                      : Text(
                          _error!,
                          key: const Key('pin-error'),
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                ),
                PinPad(
                  value: _pin,
                  onChanged: (v) => setState(() {
                    _pin = v;
                    _error = null;
                  }),
                  onSubmit: _submit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
