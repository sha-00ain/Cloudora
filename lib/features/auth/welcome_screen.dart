import 'package:flutter/material.dart';

import '../../app/app_edition.dart';
import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../l10n/app_localizations.dart';
import 'widgets/auth_widgets.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({
    required this.onConnect,
    this.onSignUp,
    this.onCancel,
    super.key,
  });

  final VoidCallback onConnect;

  /// Only the full edition has a separate "Sign up" button.
  final VoidCallback? onSignUp;

  /// Shown while adding a further account: go back to the previous one.
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final auth = AppScope.of(context).auth;
    final full = AppEdition.current.hasChat;

    return AuthPage(
      children: [
        const Align(child: CloudoraMark(size: 72)),
        const SizedBox(height: Gaps.lg),
        Text(
          AppEdition.current.title,
          style: theme.textTheme.headlineMedium,
          textAlign: TextAlign.center,
        ),
        Text(
          full ? l.taglineFull : l.tagline,
          style: theme.textTheme.titleMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Gaps.xl),
        Text(
          full ? l.welcomeFullHeadline : l.welcomeHeadline,
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: Gaps.sm),
        Text(full ? l.welcomeFullBody : l.welcomeBody),
        const SizedBox(height: Gaps.lg),
        FilledButton.icon(
          autofocus: true,
          onPressed: auth.busy ? null : onConnect,
          icon: const Icon(Icons.login),
          label: Text(full ? l.logIn : l.connectTelegram),
        ),
        if (full && onSignUp != null) ...[
          const SizedBox(height: Gaps.sm),
          OutlinedButton.icon(
            key: const Key('welcome-sign-up'),
            onPressed: auth.busy ? null : onSignUp,
            icon: const Icon(Icons.person_add_alt_1_outlined),
            label: Text(l.signUp),
          ),
          const SizedBox(height: Gaps.sm),
          Text(
            l.welcomeNoCodeNote,
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
        if (onCancel != null) ...[
          const SizedBox(height: Gaps.sm),
          TextButton(
            key: const Key('welcome-cancel-add'),
            onPressed: auth.busy ? null : onCancel,
            child: Text(l.accountAddCancel),
          ),
        ],
        const SizedBox(height: Gaps.lg),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(Gaps.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: Gaps.sm),
                    Text(l.disclosureTitle, style: theme.textTheme.titleSmall),
                  ],
                ),
                const SizedBox(height: Gaps.sm),
                Text(l.disclosureBody, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
