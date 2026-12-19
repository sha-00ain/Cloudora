import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../domain/privacy/privacy_gateway.dart';
import '../../l10n/app_localizations.dart';
import 'privacy_controller.dart';

/// Telegram's official privacy options (who sees last seen, photo, phone
/// number; who may invite or call).
class PrivacyPage extends StatefulWidget {
  const PrivacyPage({required this.gateway, super.key});

  final PrivacyGateway gateway;

  @override
  State<PrivacyPage> createState() => _PrivacyPageState();
}

class _PrivacyPageState extends State<PrivacyPage> {
  late final PrivacyController _c = PrivacyController(widget.gateway);

  @override
  void initState() {
    super.initState();
    _c.refresh();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  String _keyLabel(AppLocalizations l, PrivacyKey k) => switch (k) {
    PrivacyKey.lastSeen => l.privacyLastSeen,
    PrivacyKey.profilePhoto => l.privacyProfilePhoto,
    PrivacyKey.phoneNumber => l.privacyPhoneNumber,
    PrivacyKey.chatInvites => l.privacyChatInvites,
    PrivacyKey.calls => l.privacyCalls,
    PrivacyKey.findByPhone => l.privacyFindByPhone,
    PrivacyKey.bio => l.privacyBio,
    PrivacyKey.birthdate => l.privacyBirthdate,
    PrivacyKey.forwards => l.privacyForwards,
    PrivacyKey.peerToPeer => l.privacyPeerToPeer,
    PrivacyKey.voiceMessages => l.privacyVoiceMessages,
  };

  String _audienceLabel(AppLocalizations l, PrivacyAudience a) => switch (a) {
    PrivacyAudience.everybody => l.privacyEverybody,
    PrivacyAudience.contacts => l.privacyContacts,
    PrivacyAudience.nobody => l.privacyNobody,
  };

  IconData _icon(PrivacyKey k) => switch (k) {
    PrivacyKey.lastSeen => Icons.visibility_outlined,
    PrivacyKey.profilePhoto => Icons.account_circle_outlined,
    PrivacyKey.phoneNumber => Icons.phone_outlined,
    PrivacyKey.chatInvites => Icons.group_add_outlined,
    PrivacyKey.calls => Icons.call_outlined,
    PrivacyKey.findByPhone => Icons.person_search_outlined,
    PrivacyKey.bio => Icons.info_outline,
    PrivacyKey.voiceMessages => Icons.mic_none,
    PrivacyKey.birthdate => Icons.cake_outlined,
    PrivacyKey.forwards => Icons.forward_outlined,
    PrivacyKey.peerToPeer => Icons.swap_calls,
  };

  Future<void> _pick(PrivacyKey key) async {
    final l = AppLocalizations.of(context);
    final current = _c.valueOf(key);
    final choice = await showModalBottomSheet<PrivacyAudience>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(Gaps.md),
              child: Text(
                _keyLabel(l, key),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final a in key.audiences)
              ListTile(
                key: Key('privacy-choice-${a.name}'),
                title: Text(_audienceLabel(l, a)),
                trailing: a == current ? const Icon(Icons.check) : null,
                onTap: () => Navigator.of(context).pop(a),
              ),
          ],
        ),
      ),
    );
    if (choice != null) await _c.set(key, choice);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.privacyPageTitle)),
      body: ListenableBuilder(
        listenable: _c,
        builder: (context, _) {
          if (_c.load == PrivacyLoad.loading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (_c.load == PrivacyLoad.failed) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(Gaps.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l.privacyLoadFailed, textAlign: TextAlign.center),
                    const SizedBox(height: Gaps.md),
                    FilledButton(
                      key: const Key('privacy-retry'),
                      onPressed: _c.refresh,
                      child: Text(l.privacyRetry),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(Gaps.md),
            children: [
              Text(l.privacyPageIntro, style: theme.textTheme.bodyMedium),
              const SizedBox(height: Gaps.md),
              if (_c.saveFailed)
                Padding(
                  padding: const EdgeInsets.only(bottom: Gaps.sm),
                  child: Text(
                    l.privacySaveFailed,
                    key: const Key('privacy-save-failed'),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              for (final k in PrivacyKey.values)
                ListTile(
                  key: Key('privacy-${k.name}'),
                  leading: Icon(_icon(k)),
                  title: Text(_keyLabel(l, k)),
                  subtitle: Text(_audienceLabel(l, _c.valueOf(k)!)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _pick(k),
                ),
              const SizedBox(height: Gaps.sm),
              Text(l.privacyLastSeenNote, style: theme.textTheme.bodySmall),
            ],
          );
        },
      ),
    );
  }
}
