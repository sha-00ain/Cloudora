import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../domain/security/security_gateway.dart';
import '../../l10n/app_localizations.dart';
import '../settings/settings_widgets.dart';

/// Two-step verification: set, change or remove the password.
class TwoStepPage extends StatefulWidget {
  const TwoStepPage({required this.gateway, super.key});

  final SecurityGateway gateway;

  @override
  State<TwoStepPage> createState() => _TwoStepPageState();
}

class _TwoStepPageState extends State<TwoStepPage> {
  PasswordState? _state;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final s = await widget.gateway.passwordState();
      if (mounted) setState(() => _state = s);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _openForm({required bool change}) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _PasswordForm(
          gateway: widget.gateway,
          hasPassword: _state?.hasPassword ?? false,
          change: change,
        ),
      ),
    );
    if (saved == true) await _load();
  }

  Future<void> _remove() async {
    final l = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(l.twoStepRemoveConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.cancel),
          ),
          FilledButton(
            key: const Key('two-step-remove-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.twoStepRemove),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _PasswordForm(
          gateway: widget.gateway,
          hasPassword: true,
          change: false,
          removing: true,
        ),
      ),
    );
    if (saved == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final s = _state;
    return SettingsSubPage(
      title: l.securityTwoStep,
      children: [
        Padding(
          padding: const EdgeInsets.all(Gaps.sm),
          child: Text(l.twoStepIntro),
        ),
        if (_failed)
          SettingsGroup(children: [ListTile(title: Text(l.twoStepLoadFailed))])
        else if (s == null)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          )
        else
          SettingsGroup(
            children: [
              if (!s.hasPassword)
                ListTile(
                  key: const Key('two-step-set'),
                  leading: const Icon(Icons.password),
                  title: Text(l.twoStepSet),
                  onTap: () => _openForm(change: false),
                )
              else ...[
                ListTile(
                  key: const Key('two-step-change'),
                  leading: const Icon(Icons.password),
                  title: Text(l.twoStepChange),
                  onTap: () => _openForm(change: true),
                ),
                ListTile(
                  key: const Key('two-step-remove'),
                  leading: const Icon(Icons.lock_open_outlined),
                  title: Text(l.twoStepRemove),
                  onTap: _remove,
                ),
                if (!s.hasRecoveryEmail)
                  Padding(
                    padding: const EdgeInsets.all(Gaps.md),
                    child: Text(
                      l.twoStepNoRecovery,
                      key: const Key('two-step-no-recovery'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
            ],
          ),
      ],
    );
  }
}

class _PasswordForm extends StatefulWidget {
  const _PasswordForm({
    required this.gateway,
    required this.hasPassword,
    required this.change,
    this.removing = false,
  });

  final SecurityGateway gateway;
  final bool hasPassword;
  final bool change;
  final bool removing;

  @override
  State<_PasswordForm> createState() => _PasswordFormState();
}

class _PasswordFormState extends State<_PasswordForm> {
  final _old = TextEditingController();
  final _new = TextEditingController();
  final _repeat = TextEditingController();
  final _hint = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _old.dispose();
    _new.dispose();
    _repeat.dispose();
    _hint.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l = AppLocalizations.of(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (!widget.removing) {
      if (_new.text.isEmpty) {
        setState(() => _error = l.twoStepEmpty);
        return;
      }
      if (_new.text != _repeat.text) {
        setState(() => _error = l.twoStepMismatch);
        return;
      }
    } else if (_old.text.isEmpty) {
      setState(() => _error = l.twoStepEmpty);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.gateway.setPassword(
        oldPassword: widget.hasPassword ? _old.text : '',
        newPassword: widget.removing ? '' : _new.text,
        hint: widget.removing ? '' : _hint.text.trim(),
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text(widget.removing ? l.twoStepRemoved : l.twoStepSaved),
        ),
      );
      navigator.pop(true);
    } on SecurityException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.kind == SecurityError.wrongPassword
            ? l.twoStepWrong
            : l.twoStepFailed;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l.twoStepFailed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final needOld = widget.hasPassword;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.removing
              ? l.twoStepRemove
              : (widget.change ? l.twoStepChange : l.twoStepSet),
        ),
        actions: [
          TextButton(
            key: const Key('two-step-save'),
            onPressed: _busy ? null : _save,
            child: Text(l.profileSave),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(Gaps.lg),
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (needOld)
            TextField(
              key: const Key('two-step-old'),
              controller: _old,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              decoration: InputDecoration(labelText: l.twoStepOld),
            ),
          if (!widget.removing) ...[
            const SizedBox(height: Gaps.md),
            TextField(
              key: const Key('two-step-new'),
              controller: _new,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              decoration: InputDecoration(labelText: l.twoStepNew),
            ),
            const SizedBox(height: Gaps.md),
            TextField(
              key: const Key('two-step-repeat'),
              controller: _repeat,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              decoration: InputDecoration(labelText: l.twoStepRepeat),
            ),
            const SizedBox(height: Gaps.md),
            TextField(
              key: const Key('two-step-hint'),
              controller: _hint,
              decoration: InputDecoration(labelText: l.twoStepHint),
            ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: Gaps.md),
              child: Text(
                _error!,
                key: const Key('two-step-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }
}
