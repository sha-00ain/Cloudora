import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../domain/auth/auth_state.dart';
import '../../domain/auth/phone_validation.dart';
import '../../l10n/app_localizations.dart';
import 'widgets/auth_widgets.dart';

class CodeScreen extends StatefulWidget {
  const CodeScreen({required this.info, super.key});

  final AuthWaitingForCode info;

  @override
  State<CodeScreen> createState() => _CodeScreenState();
}

class _CodeScreenState extends State<CodeScreen> {
  final _code = TextEditingController();
  Timer? _timer;
  var _remaining = 0;
  var _formatError = false;

  @override
  void initState() {
    super.initState();
    _startCountdown();
  }

  @override
  void didUpdateWidget(CodeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new code was issued (e.g. after "send another way").
    if (!identical(oldWidget.info, widget.info)) {
      _code.clear();
      _startCountdown();
    }
  }

  void _startCountdown() {
    _timer?.cancel();
    _remaining = widget.info.resendTimeoutSeconds;
    if (_remaining > 0) {
      _timer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return;
        setState(() => _remaining--);
        if (_remaining <= 0) t.cancel();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final auth = AppScope.of(context).auth;
    if (!isPlausibleLoginCode(_code.text)) {
      setState(() => _formatError = true);
      return;
    }
    setState(() => _formatError = false);
    await auth.submitCode(_code.text.trim());
  }

  String _sentText(AppLocalizations l) {
    final phone = '+${widget.info.phoneNumber}';
    return switch (widget.info.delivery) {
      CodeDelivery.telegramApp => l.codeSentTelegram(phone),
      CodeDelivery.sms => l.codeSentSms(phone),
      CodeDelivery.call => l.codeSentCall(phone),
      CodeDelivery.other => l.codeSentOther(phone),
    };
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
            Text(l.codeTitle, style: theme.textTheme.headlineSmall),
            const SizedBox(height: Gaps.sm),
            Text(_sentText(l)),
            if (widget.info.delivery == CodeDelivery.telegramApp) ...[
              const SizedBox(height: Gaps.sm),
              Text(l.codeTelegramHint, style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: Gaps.lg),
            TextField(
              controller: _code,
              enabled: !auth.busy,
              autofocus: true,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.oneTimeCode],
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
              child: auth.busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l.verify),
            ),
            const SizedBox(height: Gaps.sm),
            if (widget.info.canResend)
              OutlinedButton(
                onPressed: (auth.busy || _remaining > 0)
                    ? null
                    : auth.resendCode,
                child: Text(
                  _remaining > 0 ? l.resendIn(_remaining) : l.resendCode,
                ),
              ),
            TextButton.icon(
              key: const Key('code-use-qr'),
              onPressed: auth.busy ? null : auth.requestQrLogin,
              icon: const Icon(Icons.qr_code_2),
              label: Text(l.codeUseQr),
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
