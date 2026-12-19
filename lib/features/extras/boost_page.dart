import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/chat/telegram_extras.dart';
import '../../l10n/app_localizations.dart';
import 'extras_common.dart';

typedef _BoostData = ({
  BoostStatus status,
  List<BoostSlot> slots,
  List<Booster> boosters,
});

/// Boost level of a channel or group, how to boost it, who boosted it.
class BoostPage extends StatelessWidget {
  const BoostPage({
    required this.gateway,
    required this.chatId,
    required this.title,
    super.key,
  });

  final TelegramExtrasGateway gateway;
  final int chatId;
  final String title;

  Future<_BoostData> _load() async {
    final status = await gateway.boostStatus(chatId);
    var slots = const <BoostSlot>[];
    var boosters = const <Booster>[];
    try {
      slots = await gateway.boostSlots();
    } on Object {
      // Boosting needs Premium; the status is still shown.
    }
    try {
      boosters = await gateway.boosters(chatId);
    } on Object {
      // Only admins see the list.
    }
    return (status: status, slots: slots, boosters: boosters);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.xbTitle)),
      body: AsyncBody<_BoostData>(
        load: _load,
        builder: (context, d, reload) {
          final s = d.status;
          final span = s.nextLevelBoosts - s.currentLevelBoosts;
          final progress = span <= 0
              ? 1.0
              : ((s.boosts - s.currentLevelBoosts) / span).clamp(0.0, 1.0);
          final free = d.slots.where((x) => x.boostedChatId == 0).toList();
          return ListView(
            key: const Key('boost-page'),
            padding: const EdgeInsets.all(16),
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(
                l.xbLevel(s.level),
                key: const Key('boost-level'),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: progress),
              const SizedBox(height: 4),
              Text(
                s.nextLevelBoosts == 0
                    ? l.xbMaxLevel(s.boosts)
                    : l.xbProgress(s.boosts, s.nextLevelBoosts),
              ),
              const SizedBox(height: 4),
              Text(
                l.xbPremium(
                  s.premiumMembers,
                  s.premiumPercent.toStringAsFixed(1),
                ),
              ),
              const SizedBox(height: 16),
              if (d.slots.isEmpty)
                Text(l.xbNeedPremium)
              else if (free.isEmpty)
                Text(l.xbNoFreeSlot)
              else
                FilledButton.icon(
                  key: const Key('boost-now'),
                  icon: const Icon(Icons.rocket_launch_outlined),
                  label: Text(l.xbBoost),
                  onPressed: () async {
                    if (await runExtras(
                      context,
                      () => gateway.boostChat(chatId, [free.first.id]),
                    ))
                      await reload();
                  },
                ),
              if (s.link.isNotEmpty)
                TextButton.icon(
                  key: const Key('boost-copy-link'),
                  icon: const Icon(Icons.link),
                  label: Text(l.xbCopyLink),
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    await Clipboard.setData(ClipboardData(text: s.link));
                    messenger.showSnackBar(
                      SnackBar(content: Text(l.linkCopied)),
                    );
                  },
                ),
              if (d.boosters.isNotEmpty) ...[
                const Divider(),
                Text(
                  l.xbBoosters,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                for (final b in d.boosters)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.person_outline),
                    title: Text(b.name.isEmpty ? l.xstUnknown : b.name),
                    trailing: Text('×${b.count}'),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}
