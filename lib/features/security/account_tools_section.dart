import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/security/security_gateway.dart';
import '../../l10n/app_localizations.dart';
import '../settings/settings_widgets.dart';
import '../settings/telegram_settings_pages.dart';

/// The lower part of Telegram's Privacy & Security page: auto-delete, account
/// self-destruct, saved payment info, contacts and secret-chat options.
class AccountToolsSection extends StatefulWidget {
  const AccountToolsSection({required this.tools, super.key});

  final AccountToolsGateway tools;

  @override
  State<AccountToolsSection> createState() => _AccountToolsSectionState();
}

class _AccountToolsSectionState extends State<AccountToolsSection> {
  int? _ttlDays;

  static const _ttlChoices = [30, 90, 180, 365];
  static const _autoDelete = [0, 86400, 604800, 2678400];

  @override
  void initState() {
    super.initState();
    _loadTtl();
  }

  Future<void> _loadTtl() async {
    try {
      final d = await widget.tools.accountTtlDays();
      if (mounted) setState(() => _ttlDays = d);
    } on Object {
      // Offline: the row just shows no value.
    }
  }

  String _ttlLabel(AppLocalizations l, int days) => switch (days) {
    <= 31 => l.atMonths(1),
    <= 92 => l.atMonths(3),
    <= 183 => l.atMonths(6),
    _ => l.atMonths(12),
  };

  Future<bool> _confirm(String title, String body) async {
    final l = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            key: const Key('at-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.atConfirm),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _run(Future<void> Function() job, String done) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await job();
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.atFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final s = AppScope.of(context).settings;
    final t = widget.tools;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => Column(
        children: [
          SettingsGroup(
            title: l.atAutoDeleteTitle,
            children: [
              PrefChoice(
                prefKey: 'priv.autoDelete',
                title: l.atAutoDelete,
                options: [
                  l.chatAutoDeleteOff,
                  l.chatAutoDeleteDay,
                  l.chatAutoDeleteWeek,
                  l.chatAutoDeleteMonth,
                ],
              ),
              ListTile(
                key: const Key('at-apply-autodelete'),
                title: Text(l.atApplyAutoDelete),
                onTap: () => _run(
                  () => t.setDefaultAutoDelete(
                    _autoDelete[s.number('priv.autoDelete').clamp(0, 3)],
                  ),
                  l.atDone,
                ),
              ),
            ],
          ),
          SettingsGroup(
            title: l.atDeleteAccount,
            children: [
              ListTile(
                key: const Key('at-ttl'),
                title: Text(l.atIfAway),
                trailing: Text(
                  _ttlDays == null ? '…' : _ttlLabel(l, _ttlDays!),
                ),
                onTap: () async {
                  final picked = await showDialog<int>(
                    context: context,
                    builder: (context) => SimpleDialog(
                      title: Text(l.atIfAway),
                      children: [
                        for (final d in _ttlChoices)
                          ListTile(
                            key: Key('at-ttl-$d'),
                            title: Text(_ttlLabel(l, d)),
                            onTap: () => Navigator.pop(context, d),
                          ),
                      ],
                    ),
                  );
                  if (picked == null) return;
                  await _run(() => t.setAccountTtlDays(picked), l.atDone);
                  await _loadTtl();
                },
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  l.atIfAwayHint,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
          SettingsGroup(
            title: l.atBots,
            children: [
              ListTile(
                key: const Key('at-clear-payment'),
                title: Text(l.atClearPayment),
                onTap: () async {
                  if (await _confirm(l.atClearPayment, l.atClearPaymentHint)) {
                    await _run(t.clearPaymentInfo, l.atDone);
                  }
                },
              ),
            ],
          ),
          SettingsGroup(
            title: l.atContacts,
            children: [
              ListTile(
                key: const Key('at-delete-synced'),
                title: Text(l.atDeleteSynced),
                onTap: () async {
                  if (await _confirm(l.atDeleteSynced, l.atDeleteSyncedHint)) {
                    await _run(t.deleteSyncedContacts, l.atDone);
                  }
                },
              ),
              PrefSwitch(
                prefKey: 'priv.syncContacts',
                title: l.atSyncContacts,
                fallback: true,
              ),
              SwitchListTile(
                key: const Key('at-suggest'),
                title: Text(l.atSuggest),
                subtitle: Text(l.atSuggestHint),
                value: s.flag('priv.suggest', fallback: true),
                onChanged: (v) {
                  s.setPref('priv.suggest', v);
                  _run(() => t.setSuggestFrequent(v), l.atDone);
                },
              ),
            ],
          ),
          SettingsGroup(
            title: l.atSecret,
            children: [
              PrefChoice(
                prefKey: 'priv.mapProvider',
                title: l.atMapProvider,
                options: [l.atNoPreviews, l.atOpenStreetMap],
              ),
              PrefSwitch(
                prefKey: 'priv.secretLinks',
                title: l.atLinkPreviews,
                subtitle: l.atLinkPreviewsHint,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
