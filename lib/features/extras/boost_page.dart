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
                    )) {
                      await reload();
                    }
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
              if (s.prepaid.isNotEmpty) ...[
                const Divider(),
                Text(
                  l.xbGiveaways,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                for (final g in s.prepaid)
                  ListTile(
                    key: Key('giveaway-${g.id}'),
                    dense: true,
                    leading: const Icon(Icons.card_giftcard),
                    title: Text(l.xbGiveawayWinners(g.winners)),
                    subtitle: Text(
                      g.stars > 0
                          ? l.xbGiveawayStars(g.stars)
                          : l.xbGiveawayMonths(g.months),
                    ),
                    trailing: TextButton(
                      key: Key('giveaway-start-${g.id}'),
                      onPressed: () async {
                        final r = await showDialog<_GiveawayChoice>(
                          context: context,
                          builder: (_) => const _GiveawayDialog(),
                        );
                        if (r == null || !context.mounted) return;
                        final ok = await runExtras(
                          context,
                          () => gateway.launchGiveaway(
                            chatId,
                            g,
                            winnersDate: r.date,
                            onlyNewMembers: r.onlyNew,
                            publicWinners: r.publicWinners,
                            prize: r.prize,
                          ),
                        );
                        if (ok && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(l.xbGiveawayStarted)),
                          );
                          await reload();
                        }
                      },
                      child: Text(l.xbGiveawayStart),
                    ),
                  ),
              ],
              ListTile(
                key: const Key('giveaway-create'),
                leading: const Icon(Icons.add_circle_outline),
                title: Text(l.xbGiveawayCreate),
                subtitle: Text(l.xbGiveawayNote),
                onTap: () => _createGiveaway(context, gateway, chatId),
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

Future<void> _createGiveaway(
  BuildContext context,
  TelegramExtrasGateway gateway,
  int chatId,
) async {
  final l = AppLocalizations.of(context);
  List<GiveawayOption> options;
  try {
    options = await gateway.giveawayOptions(chatId);
  } on Object {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l.xFailed)));
    }
    return;
  }
  if (!context.mounted) return;
  final option = await showDialog<GiveawayOption>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(l.xbGiveawayCreate),
      children: [
        for (var i = 0; i < options.length; i++)
          SimpleDialogOption(
            key: Key('giveaway-option-$i'),
            onPressed: () => Navigator.pop(ctx, options[i]),
            child: Text(
              '${options[i].premium ? l.xbGiveawayPremiumOpt(options[i].months) : l.xbGiveawayStarsOpt(options[i].stars)}'
              '  ·  ${(options[i].amount / 100).toStringAsFixed(2)} ${options[i].currency}',
            ),
          ),
      ],
    ),
  );
  if (option == null || !context.mounted) return;
  var winners = option.winnerChoices.first;
  if (option.winnerChoices.length > 1) {
    final w = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(l.xbGiveawayCreate),
        children: [
          for (final n in option.winnerChoices)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, n),
              child: Text(l.xbGiveawayWinners(n)),
            ),
        ],
      ),
    );
    if (w == null || !context.mounted) return;
    winners = w;
  }
  final r = await showDialog<_GiveawayChoice>(
    context: context,
    builder: (_) => const _GiveawayDialog(),
  );
  if (r == null || !context.mounted) return;
  await openPayment(
    context,
    () => gateway.createGiveawayUrl(
      chatId,
      option,
      winners,
      winnersDate: r.date,
      onlyNewMembers: r.onlyNew,
      publicWinners: r.publicWinners,
      prize: r.prize,
    ),
  );
}

class _GiveawayChoice {
  const _GiveawayChoice(
    this.date,
    this.onlyNew,
    this.publicWinners,
    this.prize,
  );
  final DateTime date;
  final bool onlyNew;
  final bool publicWinners;
  final String prize;
}

class _GiveawayDialog extends StatefulWidget {
  const _GiveawayDialog();

  @override
  State<_GiveawayDialog> createState() => _GiveawayDialogState();
}

class _GiveawayDialogState extends State<_GiveawayDialog> {
  final _prize = TextEditingController();
  var _days = 3;
  var _onlyNew = false;
  var _public = true;

  @override
  void dispose() {
    _prize.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l.xbGiveawayStart),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<int>(
              key: const Key('giveaway-days'),
              initialValue: _days,
              decoration: InputDecoration(labelText: l.xbGiveawayDate),
              items: [
                for (final d in const [1, 3, 7, 14, 30])
                  DropdownMenuItem(
                    value: d,
                    child: Text(l.xbGiveawayInDays(d)),
                  ),
              ],
              onChanged: (v) => setState(() => _days = v ?? _days),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.xbGiveawayOnlyNew),
              value: _onlyNew,
              onChanged: (v) => setState(() => _onlyNew = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.xbGiveawayPublic),
              value: _public,
              onChanged: (v) => setState(() => _public = v),
            ),
            TextField(
              controller: _prize,
              maxLength: 128,
              decoration: InputDecoration(labelText: l.xbGiveawayPrize),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          key: const Key('giveaway-ok'),
          onPressed: () => Navigator.pop(
            context,
            _GiveawayChoice(
              DateTime.now().add(Duration(days: _days)),
              _onlyNew,
              _public,
              _prize.text,
            ),
          ),
          child: Text(l.xbGiveawayStart),
        ),
      ],
    );
  }
}
