import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../data/io/location_provider.dart';
import '../../domain/chat/chat_gateway.dart';
import '../../domain/security/vault_lock.dart';
import '../../l10n/app_localizations.dart';
import '../chat/chat_picker.dart';
import '../settings/settings_controller.dart';
import '../settings/settings_widgets.dart';
import 'vault_lock_ui.dart';

/// Parental control kept on this device: a PIN, and a list of the only chats
/// that may be shown. It is a convenience guard for a shared phone, not a
/// security boundary: whoever can reinstall the app or use another Telegram
/// app can get around it.
class ParentalControl {
  ParentalControl(this.settings);

  final SettingsController settings;

  VaultLockConfig get lock => VaultLockConfig(settings, prefix: 'parent.lock');

  bool get on => settings.flag('parent.on') && lock.kind != VaultLockKind.none;

  /// Chats that stay visible while the mode is on.
  Set<int> get allowed => parseIds(settings.text('parent.allowed'));

  /// The set the chat list should be limited to, or null when the mode is off.
  Set<int>? get restriction => on ? allowed : null;

  void setAllowed(Set<int> ids) =>
      settings.setPref('parent.allowed', ids.join(','));

  void enable(String pin) {
    lock.set(VaultLockKind.pin, pin);
    settings.setPref('parent.on', true);
  }

  void disable() {
    lock.clear();
    settings.setPref('parent.on', false);
  }

  static Set<int> parseIds(String raw) => {
    for (final p in raw.split(','))
      if (int.tryParse(p.trim()) case final id?) id,
  };
}

/// Hides the settings behind the parental PIN while the mode is on.
class ParentalGate extends StatefulWidget {
  const ParentalGate({required this.child, super.key});

  final Widget child;

  @override
  State<ParentalGate> createState() => _ParentalGateState();
}

class _ParentalGateState extends State<ParentalGate> {
  bool _open = false;

  Future<void> _unlock(ParentalControl p) async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        fullscreenDialog: true,
        builder: (_) => VaultUnlockPage(lock: p.lock),
      ),
    );
    if (ok == true && mounted) setState(() => _open = true);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.maybeOf(context);
    if (scope == null) return widget.child;
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: scope.settings,
      builder: (context, _) {
        final p = ParentalControl(scope.settings);
        if (!p.on) {
          _open = false; // locks again the next time the mode is switched on
          return widget.child;
        }
        if (_open) return widget.child;
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline, size: 48),
              const SizedBox(height: 12),
              Text(l.parentalLockedNote, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('parental-unlock'),
                onPressed: () => unawaited(_unlock(p)),
                child: Text(l.parentalUnlock),
              ),
            ],
          ),
        );
      },
    );
  }
}

class ParentalPage extends StatefulWidget {
  const ParentalPage({super.key});

  @override
  State<ParentalPage> createState() => _ParentalPageState();
}

class _ParentalPageState extends State<ParentalPage> {
  final _titles = <int, String>{};

  Future<void> _toggle(ParentalControl p, bool on) async {
    if (!on) {
      p.disable();
      return;
    }
    final pin = await showDialog<String>(
      context: context,
      builder: (_) => const VaultNewSecretDialog(pattern: false),
    );
    if (pin != null) p.enable(pin);
  }

  Future<void> _add(ParentalControl p) async {
    final factory = AppScope.of(context).chatFactory;
    if (factory == null) return;
    final chat = await pickChat(context, factory());
    if (chat == null) return;
    _titles[chat.id] = chat.title;
    p.setAllowed({...p.allowed, chat.id});
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.settings,
      builder: (context, _) {
        final p = ParentalControl(scope.settings);
        return SettingsSubPage(
          title: l.parentalTitle,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(l.parentalExplain),
            ),
            SwitchListTile(
              key: const Key('parental-switch'),
              title: Text(l.parentalSwitch),
              value: p.on,
              onChanged: (v) => unawaited(_toggle(p, v)),
            ),
            if (p.on) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  l.parentalAllowedTitle,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final id in p.allowed)
                      InputChip(
                        key: Key('parental-chat-$id'),
                        label: Text(_titles[id] ?? '#$id'),
                        onDeleted: () =>
                            p.setAllowed({...p.allowed}..remove(id)),
                      ),
                    ActionChip(
                      key: const Key('parental-add'),
                      avatar: const Icon(Icons.add, size: 18),
                      label: Text(l.parentalAddChat),
                      onPressed: () => unawaited(_add(p)),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  l.parentalLimits,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// A person to alert and a one-tap message with the phone's location.
class EmergencyPage extends StatefulWidget {
  const EmergencyPage({this.location, this.gateway, super.key});

  /// For tests; defaults to the system location and the app's chat gateway.
  final LocationProvider? location;
  final ChatGateway? gateway;

  @override
  State<EmergencyPage> createState() => _EmergencyPageState();
}

class _EmergencyPageState extends State<EmergencyPage> {
  late final _text = TextEditingController();
  var _loaded = false;
  var _busy = false;

  ChatGateway? get _gateway =>
      widget.gateway ?? AppScope.maybeOf(context)?.chatFactory?.call();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final s = AppScope.maybeOf(context)?.settings;
    final saved = s?.text('sos.text') ?? '';
    _text.text = saved.isEmpty
        ? AppLocalizations.of(context).sosDefaultText
        : saved;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick(SettingsController s) async {
    final g = _gateway;
    if (g == null) return;
    final chat = await pickChat(context, g);
    if (chat == null) return;
    s
      ..setPref('sos.chatId', chat.id)
      ..setPref('sos.title', chat.title);
  }

  Future<void> _send(SettingsController s) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final g = _gateway;
    final id = s.number('sos.chatId');
    if (g == null || id == 0) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.sosSendNow),
        content: Text(l.sosConfirm(s.text('sos.title'))),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            key: const Key('sos-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.sosSendNow),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      s.setPref('sos.text', _text.text);
      await g.sendText(id, _text.text);
      if (s.flag('sos.location', fallback: true)) {
        final here = await (widget.location ?? const SystemLocationProvider())
            .current();
        if (here != null) await g.sendLocation(id, here.lat, here.lng);
      }
      messenger.showSnackBar(SnackBar(content: Text(l.sosSent)));
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.sosFailed)));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.settings,
      builder: (context, _) {
        final s = scope.settings;
        final id = s.number('sos.chatId');
        return SettingsSubPage(
          title: l.sosTitle,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(l.sosExplain),
            ),
            ListTile(
              key: const Key('sos-pick'),
              leading: const Icon(Icons.person_pin_circle_outlined),
              title: Text(id == 0 ? l.sosChoose : s.text('sos.title')),
              onTap: () => unawaited(_pick(s)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                key: const Key('sos-text'),
                controller: _text,
                maxLines: 3,
                decoration: InputDecoration(labelText: l.sosMessage),
              ),
            ),
            SwitchListTile(
              key: const Key('sos-location'),
              title: Text(l.sosLocation),
              value: s.flag('sos.location', fallback: true),
              onChanged: (v) => s.setPref('sos.location', v),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton.icon(
                key: const Key('sos-send'),
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: id == 0 || _busy ? null : () => unawaited(_send(s)),
                icon: const Icon(Icons.sos),
                label: Text(l.sosSendNow),
              ),
            ),
          ],
        );
      },
    );
  }
}
