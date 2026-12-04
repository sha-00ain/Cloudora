import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';

/// Default notification switches for private chats, groups and channels (the
/// same account-wide defaults Telegram keeps). Per-chat mute still wins.
class NotificationScopesPage extends StatefulWidget {
  const NotificationScopesPage({super.key, required this.gatewayFactory});

  final ChatGatewayFactory gatewayFactory;

  @override
  State<NotificationScopesPage> createState() => _NotificationScopesPageState();
}

class _NotificationScopesPageState extends State<NotificationScopesPage> {
  late final ChatGateway _gateway = widget.gatewayFactory();
  final _muted = <NotifyScope, bool>{};
  var _loading = true;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      for (final s in NotifyScope.values) {
        _muted[s] = await _gateway.scopeMuted(s);
      }
    } on Object {
      _failed = true;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _set(NotifyScope scope, bool notificationsOn) async {
    final before = _muted[scope] ?? false;
    setState(() => _muted[scope] = !notificationsOn);
    try {
      await _gateway.setScopeMuted(scope, !notificationsOn);
    } on Object {
      if (!mounted) return;
      setState(() => _muted[scope] = before);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).chatActionFailed)),
      );
    }
  }

  @override
  void dispose() {
    unawaited(_gateway.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final labels = {
      NotifyScope.privateChats: l.scopePrivate,
      NotifyScope.groups: l.scopeGroups,
      NotifyScope.channels: l.scopeChannels,
    };
    return Scaffold(
      appBar: AppBar(title: Text(l.scopeTitle)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _failed
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(l.groupLoadFailed),
                  TextButton(
                    onPressed: () => unawaited(_load()),
                    child: Text(l.tryAgain),
                  ),
                ],
              ),
            )
          : ListView(
              children: [
                for (final s in NotifyScope.values)
                  SwitchListTile(
                    key: Key('scope-${s.name}'),
                    title: Text(labels[s]!),
                    value: !(_muted[s] ?? false),
                    onChanged: (v) => unawaited(_set(s, v)),
                  ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    l.scopeNote,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
    );
  }
}
