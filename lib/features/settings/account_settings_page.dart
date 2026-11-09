import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/auth/auth_state.dart';
import '../../domain/profile/profile_gateway.dart';
import '../../l10n/app_localizations.dart';
import '../profile/edit_profile_page.dart';
import '../profile/profile_controller.dart';
import '../profile/sign_out.dart';
import 'settings_widgets.dart';

/// Number, username, bio, "if away for" and log out.
class AccountSettingsPage extends StatefulWidget {
  const AccountSettingsPage({super.key});

  @override
  State<AccountSettingsPage> createState() => _AccountSettingsPageState();
}

class _AccountSettingsPageState extends State<AccountSettingsPage> {
  ProfileController? _profile;
  ProfileGateway? _gateway;
  int? _ttl;
  bool _ttlFailed = false;

  static const _ttlChoices = [30, 90, 180, 365];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_gateway != null) return;
    final scope = AppScope.of(context);
    final factory = scope.profileFactory;
    if (factory == null) return;
    final g = factory();
    _gateway = g;
    _profile = ProfileController(g, onChanged: scope.auth.refreshAccount)
      ..load();
    g
        .accountTtlDays()
        .then((d) {
          if (mounted) setState(() => _ttl = d);
        })
        .catchError((Object _) {
          if (mounted) setState(() => _ttlFailed = true);
        });
  }

  @override
  void dispose() {
    _profile?.dispose();
    super.dispose();
  }

  Future<void> _setTtl(int days) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final before = _ttl;
    setState(() => _ttl = days);
    try {
      await _gateway!.setAccountTtlDays(days);
    } on Object {
      if (!mounted) return;
      setState(() => _ttl = before);
      messenger.showSnackBar(SnackBar(content: Text(l.accountTtlSaveFailed)));
    }
  }

  void _edit() {
    final c = _profile;
    if (c == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => EditProfilePage(controller: c)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final auth = AppScope.of(context).auth;
    final state = auth.state;
    final account = state is AuthAuthorized ? state.account : null;
    return ListenableBuilder(
      listenable: Listenable.merge([auth, if (_profile != null) _profile!]),
      builder: (context, _) {
        final d = _profile?.details;
        final phone = (d?.phone.isNotEmpty ?? false)
            ? d!.phone
            : account?.phoneNumber;
        final username = (d?.username.isNotEmpty ?? false)
            ? d!.username
            : account?.username;
        final bio = d?.bio ?? '';
        final editable = _profile != null;
        return SettingsSubPage(
          title: l.accountPageTitle,
          children: [
            SettingsGroup(
              children: [
                ListTile(
                  key: const Key('account-phone'),
                  title: Text(phone ?? '—'),
                  subtitle: Text(l.accountPhoneLabel),
                ),
                ListTile(
                  key: const Key('account-username'),
                  title: Text(
                    (username == null || username.isEmpty)
                        ? l.profileNoUsername
                        : '@$username',
                  ),
                  subtitle: Text(l.profileUsername),
                  onTap: editable ? _edit : null,
                ),
                ListTile(
                  key: const Key('account-bio'),
                  title: Text(bio.isEmpty ? l.profileNoBio : bio),
                  subtitle: Text(l.profileBio),
                  onTap: editable ? _edit : null,
                ),
              ],
            ),
            if (_gateway != null)
              SettingsGroup(
                title: l.accountTtlTitle,
                children: [
                  if (_ttlFailed)
                    ListTile(title: Text(l.accountTtlLoadFailed))
                  else if (_ttl == null)
                    const ListTile(title: Text('…'))
                  else
                    ChoiceRows(
                      value: _ttl!,
                      choices: _ttlChoices,
                      label: (days) => l.accountTtlMonths((days / 30).round()),
                      onChanged: _setTtl,
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Text(
                      l.accountTtlHint,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            SettingsGroup(
              children: [
                SettingsRow(
                  key: const Key('account-signout'),
                  icon: Icons.logout,
                  color: SettingsColors.red,
                  title: l.signOut,
                  onTap: auth.busy ? null : () => confirmSignOut(context),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Radio rows for a list of ints (kept small and explicit).
class ChoiceRows extends StatelessWidget {
  const ChoiceRows({
    required this.value,
    required this.choices,
    required this.label,
    required this.onChanged,
    super.key,
  });

  final int value;
  final List<int> choices;
  final String Function(int) label;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final c in choices)
        ListTile(
          key: Key('ttl-$c'),
          title: Text(label(c)),
          trailing: c == value ? const Icon(Icons.check) : null,
          onTap: () => onChanged(c),
        ),
    ],
  );
}
