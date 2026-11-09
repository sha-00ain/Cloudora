import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/auth/auth_gateway.dart';
import '../../l10n/app_localizations.dart';

/// Asks for confirmation, signs out, and tells the user what happened. With
/// other accounts present the app continues in the next one.
Future<void> confirmSignOut(BuildContext context) async {
  final l = AppLocalizations.of(context);
  final scope = AppScope.of(context);
  final auth = scope.auth;
  final accounts = scope.accounts;
  // Captured before awaiting: the shell is replaced once sign-out finishes.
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
          key: const Key('sign-out-confirm'),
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
  if (accounts != null && await accounts.accountSignedOut()) return;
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
