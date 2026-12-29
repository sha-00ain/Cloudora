import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../domain/security/security_gateway.dart';
import '../../l10n/app_localizations.dart';
import '../settings/settings_widgets.dart';

/// Devices and apps signed in to this Telegram account, with the option to
/// end a session.
class DevicesPage extends StatefulWidget {
  const DevicesPage({required this.gateway, super.key});

  final SecurityGateway gateway;

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  List<DeviceSession>? _sessions;
  List<ConnectedWebsite> _sites = const [];
  bool _failed = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final s = await widget.gateway.sessions();
      var sites = const <ConnectedWebsite>[];
      final g = widget.gateway;
      if (g case final WebsitesGateway w) {
        try {
          sites = await w.connectedWebsites();
        } on Object {
          // websites are optional; the device list still shows
        }
      }
      if (mounted) {
        setState(() {
          _sites = sites;
          _sessions = s;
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
    setState(() => _busy = true);
    try {
      await action();
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.devicesFailed)));
    }
    if (mounted) setState(() => _busy = false);
    await _load();
  }

  Future<void> _terminateOthers() async {
    final l = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(l.devicesTerminateOthersConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.cancel),
          ),
          FilledButton(
            key: const Key('devices-terminate-others-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.devicesTerminateOthers),
          ),
        ],
      ),
    );
    if (ok == true) await _run(widget.gateway.terminateOtherSessions);
  }

  String _date(BuildContext context, DateTime d) {
    final m = MaterialLocalizations.of(context);
    return '${m.formatShortDate(d)} ${m.formatTimeOfDay(TimeOfDay.fromDateTime(d))}';
  }

  Widget _tile(BuildContext context, DeviceSession s) {
    final l = AppLocalizations.of(context);
    return ListTile(
      key: Key('session-${s.id}'),
      leading: Icon(
        s.isCurrent ? Icons.phone_android : Icons.devices_other_outlined,
      ),
      title: Text(s.application.isEmpty ? s.device : s.application),
      isThreeLine: true,
      subtitle: Text(
        [
          if (s.application.isNotEmpty && s.device.isNotEmpty) s.device,
          if (s.location.isNotEmpty) s.location,
          l.devicesLastActive(_date(context, s.lastActive)),
        ].join('\n'),
      ),
      trailing: s.isCurrent
          ? null
          : IconButton(
              key: Key('session-end-${s.id}'),
              tooltip: l.devicesTerminate,
              icon: const Icon(Icons.close),
              onPressed: _busy
                  ? null
                  : () => _run(() => widget.gateway.terminateSession(s.id)),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final list = _sessions;
    final current = list?.where((s) => s.isCurrent).toList() ?? const [];
    final others = list?.where((s) => !s.isCurrent).toList() ?? const [];
    return SettingsSubPage(
      title: l.settingsMenuDevices,
      children: [
        if (_busy) const LinearProgressIndicator(),
        if (_failed)
          Padding(
            padding: const EdgeInsets.all(Gaps.lg),
            child: Column(
              children: [
                Text(l.devicesLoadFailed),
                const SizedBox(height: Gaps.sm),
                FilledButton(
                  key: const Key('devices-retry'),
                  onPressed: _load,
                  child: Text(l.privacyRetry),
                ),
              ],
            ),
          )
        else if (list == null)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          )
        else ...[
          if (current.isNotEmpty)
            SettingsGroup(
              title: l.devicesThisDevice,
              children: [for (final s in current) _tile(context, s)],
            ),
          if (others.isNotEmpty)
            SettingsGroup(
              title: l.devicesActive,
              children: [
                ListTile(
                  key: const Key('devices-terminate-others'),
                  leading: Icon(
                    Icons.remove_circle_outline,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  title: Text(
                    l.devicesTerminateOthers,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  onTap: _busy ? null : _terminateOthers,
                ),
                for (final s in others) _tile(context, s),
              ],
            )
          else
            Padding(
              padding: const EdgeInsets.all(Gaps.lg),
              child: Text(l.devicesNone, textAlign: TextAlign.center),
            ),
          if (_sites.isNotEmpty)
            SettingsGroup(
              title: l.websitesTitle,
              children: [
                ListTile(
                  key: const Key('websites-disconnect-all'),
                  leading: Icon(
                    Icons.link_off,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  title: Text(
                    l.websitesDisconnectAll,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  onTap: _busy
                      ? null
                      : () => _run(
                          (widget.gateway as WebsitesGateway)
                              .disconnectAllWebsites,
                        ),
                ),
                for (final w in _sites)
                  ListTile(
                    key: Key('website-${w.id}'),
                    leading: const Icon(Icons.language),
                    title: Text(w.domain),
                    isThreeLine: true,
                    subtitle: Text(
                      [
                        if (w.botName.isNotEmpty) w.botName,
                        [
                          w.browser,
                          w.location,
                        ].where((e) => e.isNotEmpty).join(' · '),
                        l.devicesLastActive(_date(context, w.lastActive)),
                      ].where((e) => e.isNotEmpty).join('\n'),
                    ),
                    trailing: IconButton(
                      key: Key('website-end-${w.id}'),
                      tooltip: l.websitesDisconnect,
                      icon: const Icon(Icons.close),
                      onPressed: _busy
                          ? null
                          : () => _run(
                              () => (widget.gateway as WebsitesGateway)
                                  .disconnectWebsite(w.id),
                            ),
                    ),
                  ),
              ],
            ),
        ],
      ],
    );
  }
}
