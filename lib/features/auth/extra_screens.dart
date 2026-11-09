import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../domain/auth/auth_state.dart';
import '../../l10n/app_localizations.dart';
import 'widgets/auth_widgets.dart';

Widget _busyOr(bool busy, String label) => busy
    ? const SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2),
      )
    : Text(label);

/// QR-code login: nothing to type. The user scans the code with Telegram on
/// another device (Settings > Devices > Link Desktop Device) and approves.
class QrScreen extends StatelessWidget {
  const QrScreen({required this.info, super.key});

  final AuthWaitingForQr info;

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
            Text(l.qrTitle, style: theme.textTheme.headlineSmall),
            const SizedBox(height: Gaps.sm),
            Text(l.qrSteps),
            const SizedBox(height: Gaps.lg),
            Center(
              child: info.link.isEmpty
                  ? const CircularProgressIndicator()
                  : Container(
                      padding: const EdgeInsets.all(Gaps.md),
                      color: Colors.white,
                      child: QrImageView(
                        key: const Key('qr-code'),
                        data: info.link,
                        size: 220,
                        backgroundColor: Colors.white,
                      ),
                    ),
            ),
            const SizedBox(height: Gaps.sm),
            Text(
              l.qrRefreshes,
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            if (remote != null) ErrorText(failureMessage(l, remote)),
            const SizedBox(height: Gaps.md),
            TextButton(
              onPressed: auth.busy ? null : auth.cancelLogin,
              child: Text(l.qrUsePhone),
            ),
          ],
        );
      },
    );
  }
}

/// Telegram asks for an e-mail address to send the login code to.
class EmailScreen extends StatefulWidget {
  const EmailScreen({super.key});

  @override
  State<EmailScreen> createState() => _EmailScreenState();
}

class _EmailScreenState extends State<EmailScreen> {
  final _email = TextEditingController();
  var _formatError = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _email.text.trim();
    final ok = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(text);
    setState(() => _formatError = !ok);
    if (ok) await AppScope.of(context).auth.submitEmailAddress(text);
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
        final message = _formatError
            ? l.errInvalidEmail
            : (remote == null ? null : failureMessage(l, remote));
        return AuthPage(
          children: [
            const Align(child: CloudoraMark()),
            const SizedBox(height: Gaps.lg),
            Text(l.emailTitle, style: theme.textTheme.headlineSmall),
            const SizedBox(height: Gaps.sm),
            Text(l.emailBody),
            const SizedBox(height: Gaps.lg),
            TextField(
              controller: _email,
              enabled: !auth.busy,
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(labelText: l.emailLabel),
              onChanged: (_) {
                auth.clearError();
                if (_formatError) setState(() => _formatError = false);
              },
              onSubmitted: (_) => _submit(),
            ),
            if (message != null) ErrorText(message),
            const SizedBox(height: Gaps.md),
            FilledButton(
              onPressed: auth.busy ? null : _submit,
              child: _busyOr(auth.busy, l.sendCode),
            ),
            TextButton(
              onPressed: auth.busy ? null : auth.cancelLogin,
              child: Text(l.changeNumber),
            ),
          ],
        );
      },
    );
  }
}

/// The code Telegram e-mailed.
class EmailCodeScreen extends StatefulWidget {
  const EmailCodeScreen({required this.info, super.key});

  final AuthWaitingForEmailCode info;

  @override
  State<EmailCodeScreen> createState() => _EmailCodeScreenState();
}

class _EmailCodeScreenState extends State<EmailCodeScreen> {
  final _code = TextEditingController();
  var _formatError = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _code.text.trim();
    final ok = text.length >= 4;
    setState(() => _formatError = !ok);
    if (ok) await AppScope.of(context).auth.submitEmailCode(text);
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
        final message = _formatError
            ? l.codeErrorFormat
            : (remote == null ? null : failureMessage(l, remote));
        return AuthPage(
          children: [
            const Align(child: CloudoraMark()),
            const SizedBox(height: Gaps.lg),
            Text(l.emailCodeTitle, style: theme.textTheme.headlineSmall),
            const SizedBox(height: Gaps.sm),
            Text(l.emailCodeBody(widget.info.emailPattern)),
            const SizedBox(height: Gaps.lg),
            TextField(
              controller: _code,
              enabled: !auth.busy,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(8),
              ],
              decoration: InputDecoration(labelText: l.codeFieldLabel),
              onChanged: (_) {
                auth.clearError();
                if (_formatError) setState(() => _formatError = false);
              },
              onSubmitted: (_) => _submit(),
            ),
            if (message != null) ErrorText(message),
            const SizedBox(height: Gaps.md),
            FilledButton(
              onPressed: auth.busy ? null : _submit,
              child: _busyOr(auth.busy, l.verify),
            ),
            TextButton(
              onPressed: auth.busy ? null : auth.cancelLogin,
              child: Text(l.changeNumber),
            ),
          ],
        );
      },
    );
  }
}

/// Sign-up: the number has no Telegram account yet.
class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({super.key});

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  final _first = TextEditingController();
  final _last = TextEditingController();
  var _missing = false;

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final first = _first.text.trim();
    setState(() => _missing = first.isEmpty);
    if (first.isNotEmpty) {
      await AppScope.of(context).auth.registerAccount(first, _last.text);
    }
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
        final message = _missing
            ? l.registerNameMissing
            : (remote == null ? null : failureMessage(l, remote));
        return AuthPage(
          children: [
            const Align(child: CloudoraMark()),
            const SizedBox(height: Gaps.lg),
            Text(l.registerTitle, style: theme.textTheme.headlineSmall),
            const SizedBox(height: Gaps.sm),
            Text(l.registerBody),
            const SizedBox(height: Gaps.lg),
            TextField(
              controller: _first,
              enabled: !auth.busy,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(labelText: l.firstNameLabel),
              onChanged: (_) {
                auth.clearError();
                if (_missing) setState(() => _missing = false);
              },
            ),
            const SizedBox(height: Gaps.sm),
            TextField(
              controller: _last,
              enabled: !auth.busy,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(labelText: l.lastNameLabel),
              onSubmitted: (_) => _submit(),
            ),
            if (message != null) ErrorText(message),
            const SizedBox(height: Gaps.sm),
            Text(l.registerTos, style: theme.textTheme.bodySmall),
            const SizedBox(height: Gaps.md),
            FilledButton(
              onPressed: auth.busy ? null : _submit,
              child: _busyOr(auth.busy, l.registerButton),
            ),
            TextButton(
              onPressed: auth.busy ? null : auth.cancelLogin,
              child: Text(l.changeNumber),
            ),
          ],
        );
      },
    );
  }
}
