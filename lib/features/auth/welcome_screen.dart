import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../l10n/app_localizations.dart';
import 'widgets/auth_widgets.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({required this.onConnect, super.key});

  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final auth = AppScope.of(context).auth;

    return AuthPage(
      children: [
        const Align(child: CloudoraMark(size: 72)),
        const SizedBox(height: Gaps.lg),
        Text(
          l.appName,
          style: theme.textTheme.headlineMedium,
          textAlign: TextAlign.center,
        ),
        Text(
          l.tagline,
          style: theme.textTheme.titleMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Gaps.xl),
        Text(l.welcomeHeadline, style: theme.textTheme.titleLarge),
        const SizedBox(height: Gaps.sm),
        Text(l.welcomeBody),
        const SizedBox(height: Gaps.lg),
        FilledButton.icon(
          autofocus: true,
          onPressed: auth.busy ? null : onConnect,
          icon: const Icon(Icons.login),
          label: Text(l.connectTelegram),
        ),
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
