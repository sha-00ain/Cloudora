import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../domain/auth/phone_validation.dart';
import '../../l10n/app_localizations.dart';
import 'countries.dart';
import 'widgets/auth_widgets.dart';

class PhoneScreen extends StatefulWidget {
  const PhoneScreen({this.signUp = false, super.key});

  /// Opened from "Sign up": same steps, different wording.
  final bool signUp;

  @override
  State<PhoneScreen> createState() => _PhoneScreenState();
}

class _PhoneScreenState extends State<PhoneScreen> {
  final _countryCode = TextEditingController();
  final _number = TextEditingController();
  PhoneProblem? _problem;

  @override
  void dispose() {
    _countryCode.dispose();
    _number.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final auth = AppScope.of(context).auth;
    final result = validatePhone(
      countryCode: _countryCode.text,
      nationalNumber: _number.text,
    );
    switch (result) {
      case PhoneInvalid(:final problem):
        setState(() => _problem = problem);
      case PhoneValid(:final e164):
        setState(() => _problem = null);
        await auth.submitPhone(e164);
    }
  }

  Future<void> _pickCountry() async {
    final l = AppLocalizations.of(context);
    final picked = await showModalBottomSheet<Country>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (context, controller) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gaps.md),
              child: Text(
                l.chooseCountry,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Expanded(
              child: ListView.builder(
                controller: controller,
                itemCount: kCountries.length,
                itemBuilder: (context, i) {
                  final c = kCountries[i];
                  return ListTile(
                    title: Text(c.name),
                    trailing: Text('+${c.dialCode}'),
                    onTap: () => Navigator.of(context).pop(c),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (picked != null) {
      setState(() => _countryCode.text = picked.dialCode);
    }
  }

  String? _problemText(AppLocalizations l) {
    return switch (_problem) {
      PhoneProblem.emptyCountryCode => l.phoneErrorEmptyCountry,
      PhoneProblem.badCountryCode => l.phoneErrorBadCountry,
      PhoneProblem.emptyNumber => l.phoneErrorEmptyNumber,
      PhoneProblem.badNumber => l.phoneErrorBadNumber,
      null => null,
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
        final local = _problemText(l);
        final remote = auth.error;
        final message =
            local ?? (remote == null ? null : failureMessage(l, remote));

        return AuthPage(
          children: [
            const Align(child: CloudoraMark()),
            const SizedBox(height: Gaps.lg),
            Text(
              widget.signUp ? l.signUpTitle : l.phoneTitle,
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: Gaps.sm),
            Text(widget.signUp ? l.signUpInstructions : l.phoneInstructions),
            const SizedBox(height: Gaps.lg),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 112,
                  child: TextField(
                    controller: _countryCode,
                    enabled: !auth.busy,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(3),
                    ],
                    decoration: InputDecoration(
                      labelText: l.countryCodeLabel,
                      prefixText: '+',
                    ),
                    onChanged: (_) {
                      auth.clearError();
                      if (_problem != null) setState(() => _problem = null);
                    },
                  ),
                ),
                const SizedBox(width: Gaps.sm),
                Expanded(
                  child: TextField(
                    controller: _number,
                    enabled: !auth.busy,
                    autofocus: true,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.done,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9 ]')),
                      LengthLimitingTextInputFormatter(18),
                    ],
                    decoration: InputDecoration(labelText: l.phoneNumberLabel),
                    onChanged: (_) {
                      auth.clearError();
                      if (_problem != null) setState(() => _problem = null);
                    },
                    onSubmitted: (_) => _submit(),
                  ),
                ),
              ],
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: auth.busy ? null : _pickCountry,
                icon: const Icon(Icons.public),
                label: Text(l.chooseCountry),
              ),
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
                  : Text(l.sendCode),
            ),
            const SizedBox(height: Gaps.sm),
            OutlinedButton.icon(
              key: const Key('login-qr'),
              onPressed: auth.busy ? null : auth.requestQrLogin,
              icon: const Icon(Icons.qr_code_2),
              label: Text(l.loginWithQr),
            ),
          ],
        );
      },
    );
  }
}
