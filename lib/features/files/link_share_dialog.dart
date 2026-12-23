import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../data/io/link_share_server.dart';
import '../../app/app_scope.dart';
import '../../domain/preview/share_source.dart';
import '../../l10n/app_localizations.dart';

/// Makes a browser download link for one file and shows it with a QR code.
/// Anyone who opens the link on the same network can download the file in a
/// normal browser; the app has to stay open.
Future<void> showLinkShare(
  BuildContext context, {
  required String name,
  required int size,
  required Future<ShareSource?> Function() open,
}) => showDialog<void>(
  context: context,
  builder: (_) => _LinkShareDialog(name: name, size: size, open: open),
);

class _LinkShareDialog extends StatefulWidget {
  const _LinkShareDialog({
    required this.name,
    required this.size,
    required this.open,
  });

  final String name;
  final int size;
  final Future<ShareSource?> Function() open;

  @override
  State<_LinkShareDialog> createState() => _LinkShareDialogState();
}

class _LinkShareDialogState extends State<_LinkShareDialog> {
  static const _lifetimes = [
    Duration(hours: 1),
    Duration(hours: 24),
    Duration(days: 7),
  ];
  static const _limits = [0, 1, 5, 10];

  int _life = 1;
  int _limit = 0;
  SharedLink? _link;
  List<String> _urls = const [];
  bool _busy = false;
  bool _internet = true;
  bool _advanced = false;
  final _base = TextEditingController();
  final _port = TextEditingController();
  final _bore = TextEditingController();

  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final s = AppScope.maybeOf(context)?.settings;
    if (s != null) {
      _internet = s.flag('share.internet', fallback: true);
      _base.text = s.text('share.base');
      _bore.text = s.text('share.bore');
      final port = s.number('share.port');
      _port.text = port > 0 ? '$port' : '';
    }
  }

  @override
  void dispose() {
    _base.dispose();
    _port.dispose();
    _bore.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() => _busy = true);
    final server = LinkShareServer.instance;
    final port = int.tryParse(_port.text.trim()) ?? 0;
    final settings = AppScope.maybeOf(context)?.settings;
    settings?.setPref('share.internet', _internet);
    settings?.setPref('share.base', _base.text.trim());
    settings?.setPref('share.bore', _bore.text.trim());
    settings?.setPref('share.port', port);
    server.config = ShareConfig(
      internet: _internet,
      port: port,
      customBase: _base.text.trim(),
      boreHost: _bore.text.trim(),
    );
    final link = await server.share(
      name: widget.name,
      size: widget.size,
      open: widget.open,
      lifetime: _lifetimes[_life],
      maxDownloads: _limits[_limit],
    );
    final urls = await server.addresses(link);
    if (mounted) {
      setState(() {
        _link = link;
        _urls = urls;
        _busy = false;
      });
    }
  }

  String _lifeLabel(AppLocalizations l, Duration d) => d.inDays >= 7
      ? l.linkLife7d
      : d.inHours >= 24
      ? l.linkLife24h
      : l.linkLife1h;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final link = _link;
    return AlertDialog(
      title: Text(l.linkShareTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.name, maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 12),
            if (link == null) ...[
              Text(
                l.linkLifetime,
                style: Theme.of(context).textTheme.labelLarge,
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (var i = 0; i < _lifetimes.length; i++)
                    ChoiceChip(
                      key: Key('link-life-$i'),
                      label: Text(_lifeLabel(l, _lifetimes[i])),
                      selected: _life == i,
                      onSelected: (_) => setState(() => _life = i),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                l.linkMaxDownloads,
                style: Theme.of(context).textTheme.labelLarge,
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (var i = 0; i < _limits.length; i++)
                    ChoiceChip(
                      key: Key('link-limit-$i'),
                      label: Text(
                        _limits[i] == 0 ? l.linkUnlimited : '${_limits[i]}',
                      ),
                      selected: _limit == i,
                      onSelected: (_) => setState(() => _limit = i),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                key: const Key('link-internet'),
                contentPadding: EdgeInsets.zero,
                title: Text(l.linkInternet),
                subtitle: Text(l.linkInternetNote),
                value: _internet,
                onChanged: (v) => setState(() => _internet = v),
              ),
              TextButton(
                key: const Key('link-advanced'),
                onPressed: () => setState(() => _advanced = !_advanced),
                child: Text(l.linkAdvanced),
              ),
              if (_advanced) ...[
                TextField(
                  key: const Key('link-base'),
                  controller: _base,
                  decoration: InputDecoration(
                    labelText: l.linkOwnAddress,
                    hintText: 'https://files.example.com',
                  ),
                ),
                TextField(
                  key: const Key('link-port'),
                  controller: _port,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: l.linkFixedPort),
                ),
                TextField(
                  key: const Key('link-bore'),
                  controller: _bore,
                  decoration: InputDecoration(
                    labelText: l.linkRelayHost,
                    hintText: 'bore.pub',
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                l.linkShareNote,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ] else ...[
              if (link.publicUrl == null &&
                  _internet &&
                  _base.text.trim().isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    l.linkNoInternet,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              Center(
                child: QrImageView(
                  data: _urls.first,
                  size: 160,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              for (final u in _urls.take(3))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: SelectableText(
                    u,
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: IconButton(
                    key: const Key('link-copy'),
                    tooltip: l.linkCopy,
                    icon: const Icon(Icons.copy),
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      await Clipboard.setData(ClipboardData(text: u));
                      messenger.showSnackBar(
                        SnackBar(content: Text(l.linkCopied)),
                      );
                    },
                  ),
                ),
              Text(
                l.linkShareNote,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (link != null)
          TextButton(
            key: const Key('link-stop'),
            onPressed: () async {
              final nav = Navigator.of(context);
              await LinkShareServer.instance.revoke(link.token);
              nav.pop();
            },
            child: Text(l.linkStop),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.linkDone),
        ),
        if (link == null)
          FilledButton(
            key: const Key('link-create'),
            onPressed: _busy ? null : _create,
            child: Text(l.linkCreate),
          ),
      ],
    );
  }
}

/// Lists the active links and lets the person stop them.
class SharedLinksPage extends StatefulWidget {
  const SharedLinksPage({super.key});

  @override
  State<SharedLinksPage> createState() => _SharedLinksPageState();
}

class _SharedLinksPageState extends State<SharedLinksPage> {
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final server = LinkShareServer.instance;
    return StreamBuilder<void>(
      stream: server.changes,
      builder: (context, _) {
        final links = server.active;
        return Scaffold(
          appBar: AppBar(
            title: Text(l.linksTitle),
            actions: [
              if (links.isNotEmpty)
                IconButton(
                  key: const Key('links-stop-all'),
                  tooltip: l.linksStopAll,
                  icon: const Icon(Icons.link_off),
                  onPressed: server.revokeAll,
                ),
            ],
          ),
          body: links.isEmpty
              ? Center(child: Text(l.linksEmpty))
              : ListView(
                  children: [
                    for (final k in links)
                      ListTile(
                        key: Key('link-${k.token}'),
                        leading: const Icon(Icons.link),
                        title: Text(
                          k.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(l.linkDownloads(k.downloads)),
                        trailing: IconButton(
                          icon: const Icon(Icons.close),
                          tooltip: l.linkStop,
                          onPressed: () => server.revoke(k.token),
                        ),
                      ),
                  ],
                ),
        );
      },
    );
  }
}
