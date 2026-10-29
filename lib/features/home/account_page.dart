import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../domain/auth/auth_gateway.dart';
import '../../domain/auth/auth_state.dart';
import '../../l10n/app_localizations.dart';

class AccountPage extends StatelessWidget {
  const AccountPage({super.key});

  Future<void> _confirmSignOut(BuildContext context) async {
    final l = AppLocalizations.of(context);
    final auth = AppScope.of(context).auth;
    // Capture before awaiting: the shell is replaced once sign-out finishes.
    final messenger = ScaffoldMessenger.of(context);

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.signOutTitle),
        content: Text(l.signOutBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.signOut),
          ),
        ],
      ),
    );
    if (ok != true) return;

    await auth.logOut();
    final result = auth.takeLogoutResult();
    if (result == null) return;
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(switch (result) {
          LogoutResult.sessionRevokedAndLocalDeleted => l.signedOutRemote,
          LogoutResult.localDeletedRemoteUnconfirmed => l.signedOutLocalOnly,
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final auth = AppScope.of(context).auth;

    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) {
        final state = auth.state;
        final account = state is AuthAuthorized ? state.account : null;
        final name = account?.displayName ?? l.accountUnknown;
        final initial = name.trim().isEmpty
            ? '?'
            : String.fromCharCode(name.trim().runes.first).toUpperCase();

        return ListView(
          padding: const EdgeInsets.all(Gaps.lg),
          children: [
            Text(l.accountTitle, style: theme.textTheme.headlineSmall),
            const SizedBox(height: Gaps.md),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(Gaps.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 28,
                          backgroundColor: theme.colorScheme.primaryContainer,
                          child: Text(
                            initial,
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: theme.colorScheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                        const SizedBox(width: Gaps.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(name, style: theme.textTheme.titleMedium),
                              if (account?.username != null)
                                Text('@${account!.username}'),
                              if (account?.phoneNumber != null)
                                Text(account!.phoneNumber!),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Gaps.md),
                    _ConnectionChip(status: auth.connection),
                  ],
                ),
              ),
            ),
            const SizedBox(height: Gaps.lg),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: auth.busy ? null : () => _confirmSignOut(context),
                icon: const Icon(Icons.logout),
                label: Text(l.signOut),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ConnectionChip extends StatelessWidget {
  const _ConnectionChip({required this.status});

  final ConnectionStatus status;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final (icon, label, color) = switch (status) {
      ConnectionStatus.ready => (
        Icons.check_circle_outline,
        l.statusConnected,
        scheme.primary,
      ),
      ConnectionStatus.updating => (
        Icons.sync,
        l.statusUpdating,
        scheme.tertiary,
      ),
      ConnectionStatus.connecting => (
        Icons.sync,
        l.statusConnecting,
        scheme.tertiary,
      ),
      ConnectionStatus.waitingForNetwork => (
        Icons.wifi_off,
        l.statusWaitingNetwork,
        scheme.error,
      ),
    };
    return Semantics(
      container: true,
      label: label,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: Gaps.xs),
          Text(label, style: TextStyle(color: color)),
        ],
      ),
    );
  }
}
