import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../domain/auth/auth_state.dart';
import '../../l10n/app_localizations.dart';
import 'widgets/auth_widgets.dart';

class PasswordScreen extends StatefulWidget {
  const PasswordScreen({required this.info, super.key});

  final AuthWaitingForPassword info;

  @override
  State<PasswordScreen> createState() => _PasswordScreenState();
}

class _PasswordScreenState extends State<PasswordScreen> {
  final _password = TextEditingController();
  var _obscure = true;

  @override
  void dispose() {
    // Do not keep the password around longer than necessary.
    _password.clear();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final auth = AppScope.of(context).auth;
    if (_password.text.isEmpty) return;
    await auth.submitPassword(_password.text);
    // A wrong password stays on this screen; clear it so it is not reused.
    if (mounted && auth.error != null) _password.clear();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final auth = AppScope.of(context).auth;

    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) {
        final remote = auth.error;
        return AuthPage(
          children: [
            const Align(child: CloudoraMark()),
            const SizedBox(height: Gaps.lg),
            Text(l.passwordTitle, style: theme.textTheme.headlineSmall),
            const SizedBox(height: Gaps.sm),
            Text(l.passwordBody),
            if (widget.info.hint.isNotEmpty) ...[
              const SizedBox(height: Gaps.xs),
              Text(
                l.passwordHint(widget.info.hint),
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: Gaps.lg),
            TextField(
              controller: _password,
              enabled: !auth.busy,
              autofocus: true,
              obscureText: _obscure,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: l.passwordFieldLabel,
                suffixIcon: IconButton(
                  tooltip: _obscure ? l.showPassword : l.hidePassword,
                  icon: Icon(
                    _obscure ? Icons.visibility : Icons.visibility_off,
                  ),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              onChanged: (_) => auth.clearError(),
              onSubmitted: (_) => _submit(),
            ),
            if (remote != null) ErrorText(failureMessage(l, remote)),
            const SizedBox(height: Gaps.md),
            FilledButton(
              onPressed: auth.busy ? null : _submit,
              child: auth.busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l.continueLabel),
            ),
          ],
        );
      },
    );
  }
}
