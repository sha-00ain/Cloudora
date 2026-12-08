import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../domain/security/security_gateway.dart';
import '../../l10n/app_localizations.dart';

/// Proxies for Telegram's connection (SOCKS5, HTTP, MTProto). Cloudora does
/// not offer or recommend any proxy; the user adds the ones they trust.
class ProxyPage extends StatefulWidget {
  const ProxyPage({required this.gateway, super.key});

  final SecurityGateway gateway;

  @override
  State<ProxyPage> createState() => _ProxyPageState();
}

class _ProxyPageState extends State<ProxyPage> {
  List<ProxyInfo>? _list;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.gateway.proxies();
      if (mounted) {
        setState(() {
          _list = r;
          _failed = false;
        });
      }
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.proxyFailed)));
    }
    await _load();
  }

  Future<void> _add() async {
    final l = AppLocalizations.of(context);
    var kind = ProxyKind.socks5;
    final server = TextEditingController();
    final port = TextEditingController();
    final user = TextEditingController();
    final pass = TextEditingController();
    final secret = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final p = int.tryParse(port.text);
          final valid =
              server.text.trim().isNotEmpty &&
              p != null &&
              p > 0 &&
              p < 65536 &&
              (kind != ProxyKind.mtproto || secret.text.trim().isNotEmpty);
          return AlertDialog(
            title: Text(l.proxyAdd),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButton<ProxyKind>(
                    key: const Key('proxy-kind'),
                    value: kind,
                    isExpanded: true,
                    items: const [
                      DropdownMenuItem(
                        value: ProxyKind.socks5,
                        child: Text('SOCKS5'),
                      ),
                      DropdownMenuItem(
                        value: ProxyKind.http,
                        child: Text('HTTP'),
                      ),
                      DropdownMenuItem(
                        value: ProxyKind.mtproto,
                        child: Text('MTProto'),
                      ),
                    ],
                    onChanged: (k) => setState(() => kind = k ?? kind),
                  ),
                  TextField(
                    key: const Key('proxy-server'),
                    controller: server,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(labelText: l.proxyServer),
                  ),
                  TextField(
                    key: const Key('proxy-port'),
                    controller: port,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(labelText: l.proxyPort),
                  ),
                  if (kind == ProxyKind.mtproto)
                    TextField(
                      key: const Key('proxy-secret'),
                      controller: secret,
                      obscureText: true,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(labelText: l.proxySecret),
                    )
                  else ...[
                    TextField(
                      key: const Key('proxy-user'),
                      controller: user,
                      decoration: InputDecoration(labelText: l.proxyUser),
                    ),
                    TextField(
                      key: const Key('proxy-pass'),
                      controller: pass,
                      obscureText: true,
                      decoration: InputDecoration(labelText: l.proxyPassword),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l.cancel),
              ),
              FilledButton(
                key: const Key('proxy-save'),
                onPressed: valid ? () => Navigator.pop(ctx, true) : null,
                child: Text(l.noteSave),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true) return;
    await _run(
      () => widget.gateway.addProxy(
        server: server.text,
        port: int.parse(port.text),
        kind: kind,
        username: user.text,
        password: pass.text,
        secret: secret.text.trim(),
      ),
    );
  }

  String _kindLabel(ProxyKind k) => switch (k) {
    ProxyKind.socks5 => 'SOCKS5',
    ProxyKind.http => 'HTTP',
    ProxyKind.mtproto => 'MTProto',
  };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final list = _list;
    Widget body;
    if (_failed) {
      body = Center(child: Text(l.proxyFailed));
    } else if (list == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = ListView(
        padding: const EdgeInsets.all(Gaps.md),
        children: [
          Text(l.proxyNote),
          const SizedBox(height: Gaps.sm),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.all(Gaps.lg),
              child: Text(
                l.proxyEmpty,
                key: const Key('proxy-empty'),
                textAlign: TextAlign.center,
              ),
            ),
          for (final p in list)
            ListTile(
              key: Key('proxy-${p.id}'),
              leading: Icon(
                p.enabled ? Icons.vpn_lock : Icons.vpn_lock_outlined,
              ),
              title: Text('${p.server}:${p.port}'),
              subtitle: Text(
                '${_kindLabel(p.kind)}${p.enabled ? ' · ${l.proxyInUse}' : ''}',
              ),
              onTap: () => _run(
                () => p.enabled
                    ? widget.gateway.disableProxy()
                    : widget.gateway.enableProxy(p.id),
              ),
              trailing: IconButton(
                key: Key('proxy-remove-${p.id}'),
                tooltip: l.removeLabel,
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _run(() => widget.gateway.removeProxy(p.id)),
              ),
            ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(l.proxyTitle)),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('proxy-add'),
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: Text(l.proxyAdd),
      ),
      body: body,
    );
  }
}
