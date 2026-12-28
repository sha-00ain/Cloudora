import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/chat/chat_gateway.dart';
import '../../l10n/app_localizations.dart';

/// Low-data mode and clearing the phone-book contacts Telegram may hold.
/// Cloudora itself never uploads the phone book.
class DataControlsPage extends StatefulWidget {
  const DataControlsPage({super.key, required this.gatewayFactory});

  final ChatGatewayFactory gatewayFactory;

  @override
  State<DataControlsPage> createState() => _DataControlsPageState();
}

class _DataControlsPageState extends State<DataControlsPage> {
  late final ChatGateway _gateway = widget.gatewayFactory();
  var _busy = false;

  @override
  void dispose() {
    unawaited(_gateway.dispose());
    super.dispose();
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _setLowData(bool on) async {
    final settings = AppScope.of(context).settings;
    final l = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      await _gateway.setLowData(on);
      settings.setLowData(on);
    } on Object {
      _say(l.chatActionFailed);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _clearContacts() async {
    final l = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.contactsClearTitle),
        content: Text(l.contactsClearBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            key: const Key('contacts-clear-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.contactsClear),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await _gateway.clearImportedContacts();
      _say(l.contactsCleared);
    } on Object {
      _say(l.chatActionFailed);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final settings = AppScope.of(context).settings;
    return Scaffold(
      appBar: AppBar(title: Text(l.dataControlsTitle)),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => ListView(
          children: [
            SwitchListTile(
              key: const Key('low-data'),
              secondary: const Icon(Icons.data_saver_on_outlined),
              title: Text(l.lowDataTitle),
              subtitle: Text(l.lowDataNote),
              value: settings.lowData,
              onChanged: _busy ? null : _setLowData,
            ),
            ListTile(
              key: const Key('contacts-clear'),
              leading: const Icon(Icons.contacts_outlined),
              title: Text(l.contactsClear),
              subtitle: Text(l.contactsSyncNote),
              enabled: !_busy,
              onTap: _clearContacts,
            ),
          ],
        ),
      ),
    );
  }
}
