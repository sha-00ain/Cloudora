import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../domain/security/security_gateway.dart';
import '../../l10n/app_localizations.dart';
import '../settings/settings_widgets.dart';

class BlockedUsersPage extends StatefulWidget {
  const BlockedUsersPage({required this.gateway, super.key});

  final SecurityGateway gateway;

  @override
  State<BlockedUsersPage> createState() => _BlockedUsersPageState();
}

class _BlockedUsersPageState extends State<BlockedUsersPage> {
  List<BlockedUser>? _users;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final u = await widget.gateway.blockedUsers();
      if (mounted) setState(() => _users = u);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _unblock(BlockedUser u) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.gateway.unblock(u.id);
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.devicesFailed)));
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final users = _users;
    return SettingsSubPage(
      title: l.securityBlocked,
      children: [
        if (_failed)
          Padding(
            padding: const EdgeInsets.all(Gaps.lg),
            child: Text(l.securityBlockedFailed),
          )
        else if (users == null)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          )
        else if (users.isEmpty)
          Padding(
            padding: const EdgeInsets.all(Gaps.lg),
            child: Text(l.securityBlockedEmpty, textAlign: TextAlign.center),
          )
        else
          SettingsGroup(
            children: [
              for (final u in users)
                ListTile(
                  key: Key('blocked-${u.id}'),
                  leading: const CircleAvatar(child: Icon(Icons.block)),
                  title: Text(u.name),
                  trailing: TextButton(
                    key: Key('unblock-${u.id}'),
                    onPressed: () => _unblock(u),
                    child: Text(l.securityUnblock),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
