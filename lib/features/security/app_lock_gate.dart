import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../domain/security/passcode_service.dart';
import '../../l10n/app_localizations.dart';
import 'pin_pad.dart';

/// Covers the whole app with the lock screen while the passcode is needed,
/// and locks again after the app has been in the background long enough.
class AppLockGate extends StatefulWidget {
  const AppLockGate({required this.service, required this.child, super.key});

  final PasscodeService service;
  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        widget.service.onBackground();
      case AppLifecycleState.resumed:
        widget.service.onForeground();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.service,
    builder: (context, _) => Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (widget.service.locked)
          Positioned.fill(child: LockScreen(service: widget.service)),
      ],
    ),
  );
}

class LockScreen extends StatefulWidget {
  const LockScreen({required this.service, super.key});

  final PasscodeService service;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  String _pin = '';
  bool _wrong = false;

  @override
  void initState() {
    super.initState();
    if (widget.service.biometricEnabled) {
      // Ask once the first frame is up so the prompt has a window to attach to.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_biometric()),
      );
    }
  }

  Future<void> _biometric() async {
    if (!mounted) return;
    final reason = AppLocalizations.of(context).biometricReason;
    await widget.service.unlockWithBiometric(reason: reason);
  }

  Future<void> _submit() async {
    final ok = await widget.service.unlock(_pin);
    if (!mounted) return;
    setState(() {
      _wrong = !ok;
      _pin = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final wait = widget.service.waitRemaining;
    final message = wait != null
        ? l.passcodeWait(wait.inSeconds + 1)
        : (_wrong ? l.passcodeWrong : null);
    return Scaffold(
      key: const Key('lock-screen'),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Gaps.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: 48,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: Gaps.md),
                Text(l.passcodeEnter, style: theme.textTheme.titleMedium),
                const SizedBox(height: Gaps.sm),
                SizedBox(
                  height: 24,
                  child: message == null
                      ? null
                      : Text(
                          message,
                          key: const Key('lock-message'),
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                ),
                const SizedBox(height: Gaps.md),
                PinPad(
                  value: _pin,
                  onChanged: (v) => setState(() {
                    _pin = v;
                    _wrong = false;
                  }),
                  onSubmit: _submit,
                ),
                if (widget.service.biometricEnabled)
                  TextButton.icon(
                    key: const Key('lock-biometric'),
                    onPressed: () => unawaited(_biometric()),
                    icon: const Icon(Icons.fingerprint),
                    label: Text(l.biometricUse),
                  ),
                const SizedBox(height: Gaps.lg),
                Text(
                  l.passcodeForgot,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
