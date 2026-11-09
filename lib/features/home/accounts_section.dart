import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../domain/accounts/accounts_controller.dart';
import '../../domain/auth/auth_state.dart';
import '../../l10n/app_localizations.dart';
import '../settings/settings_widgets.dart';

/// Account switcher shown in Profile: every signed-in account, one tap to
/// switch, and "Add account".
class AccountsSection extends StatefulWidget {
  const AccountsSection({required this.accounts, super.key});

  final AccountsController accounts;

  @override
  State<AccountsSection> createState() => _AccountsSectionState();
}

class _AccountsSectionState extends State<AccountsSection> {
  bool _synced = false;
  Listenable? _watched;
  late final VoidCallback _listener;

  /// Remembers the active account's name and number for the list.
  void _sync(AuthState state) {
    if (state is! AuthAuthorized) return;
    final a = state.account;
    if (a == null) return;
    widget.accounts.rememberActive(label: a.displayName, phone: a.phoneNumber);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_synced) return;
    _synced = true;
    final auth = AppScope.of(context).auth;
    _listener = () => _sync(auth.state);
    _watched = auth..addListener(_listener);
    _sync(auth.state);
  }

  @override
  void dispose() {
    _watched?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: widget.accounts,
      builder: (context, _) {
        final c = widget.accounts;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SettingsGroup(
              title: l.accountsTitle,
              children: [
                for (final a in c.accounts)
                  ListTile(
                    key: Key('account-${a.id}'),
                    leading: CircleAvatar(
                      backgroundColor: _colorFor(a.id),
                      foregroundColor: Colors.white,
                      child: Text(_initial(a.label)),
                    ),
                    title: Text(a.label.isEmpty ? l.accountNew : a.label),
                    subtitle: a.phone == null ? null : Text(a.phone!),
                    trailing: a.id == c.activeId
                        ? Icon(
                            Icons.check_circle,
                            color: theme.colorScheme.primary,
                          )
                        : const Icon(Icons.chevron_right),
                    onTap: a.id == c.activeId ? null : () => c.switchTo(a.id),
                  ),
                if (c.canAdd)
                  ListTile(
                    key: const Key('account-add'),
                    leading: CircleAvatar(
                      backgroundColor: theme.colorScheme.primaryContainer,
                      foregroundColor: theme.colorScheme.onPrimaryContainer,
                      child: const Icon(Icons.add),
                    ),
                    title: Text(l.accountAdd),
                    onTap: c.addAccount,
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.sm, 0, Gaps.sm, Gaps.md),
              child: Text(l.accountsHint, style: theme.textTheme.bodySmall),
            ),
          ],
        );
      },
    );
  }

  static const _palette = [
    Color(0xFFE5668C),
    Color(0xFF3AA6D8),
    Color(0xFF6BBF59),
    Color(0xFFE59A3D),
    Color(0xFF8E6FD8),
  ];

  /// A stable colour per account, like Telegram's letter avatars.
  static Color _colorFor(String id) =>
      _palette[id.codeUnits.fold<int>(0, (a, b) => a + b) % _palette.length];

  static String _initial(String label) => label.trim().isEmpty
      ? '?'
      : String.fromCharCode(label.trim().runes.first).toUpperCase();
}
