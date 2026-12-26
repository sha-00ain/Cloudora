import 'package:flutter/material.dart';

import '../../domain/chat/telegram_extras.dart';
import '../../l10n/app_localizations.dart';
import 'extras_common.dart';

/// Telegram Stars balance and history, plus the gifts you received.
/// Buying Stars is store-billed and is not available here.
class StarsPage extends StatelessWidget {
  const StarsPage({required this.gateway, super.key});

  final TelegramExtrasGateway gateway;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final m = MaterialLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.xsTitle)),
      body: AsyncBody<({StarsOverview stars, List<ReceivedGiftInfo> gifts})>(
        load: () async {
          final stars = await gateway.stars();
          var gifts = const <ReceivedGiftInfo>[];
          try {
            gifts = await gateway.receivedGifts();
          } on Object {
            // Gifts are optional here.
          }
          return (stars: stars, gifts: gifts);
        },
        builder: (context, d, reload) => ListView(
          key: const Key('stars-page'),
          children: [
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Icon(
                    Icons.star_rounded,
                    size: 48,
                    color: Color(0xFFF5A623),
                  ),
                  Text(
                    '${d.stars.balance}',
                    key: const Key('stars-balance'),
                    style: Theme.of(context).textTheme.displaySmall,
                  ),
                  Text(l.xsBalance),
                  const SizedBox(height: 8),
                  const SizedBox(height: 4),
                  FilledButton.icon(
                    key: const Key('stars-buy'),
                    icon: const Icon(Icons.add),
                    label: Text(l.xsBuy),
                    onPressed: () => _buy(context),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l.xsBuyNote,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            if (d.gifts.isNotEmpty) ...[
              ListTile(
                title: Text(
                  l.xsReceivedGifts,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              for (final g in d.gifts)
                ListTile(
                  key: Key('gift-${g.id}'),
                  leading: const Icon(Icons.card_giftcard),
                  title: Text(g.from.isEmpty ? l.xstUnknown : g.from),
                  subtitle: Text(
                    g.text.isEmpty ? m.formatShortDate(g.date) : g.text,
                  ),
                  trailing: g.canUpgrade && !g.upgraded
                      ? TextButton(
                          key: Key('gift-upgrade-${g.id}'),
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text(l.xsUpgradeTitle),
                                content: Text(
                                  g.upgradePrepaid
                                      ? l.xsUpgradePrepaid
                                      : l.xsUpgradeAsk(g.upgradeStars),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: Text(l.cancel),
                                  ),
                                  FilledButton(
                                    key: const Key('gift-upgrade-ok'),
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: Text(l.xsUpgrade),
                                  ),
                                ],
                              ),
                            );
                            if (ok != true || !context.mounted) return;
                            if (await runExtras(
                                  context,
                                  () => gateway.upgradeGift(g),
                                ) &&
                                context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(l.xsUpgraded)),
                              );
                              await reload();
                            }
                          },
                          child: Text(l.xsUpgrade),
                        )
                      : (g.stars > 0 ? Text('${g.stars} ★') : null),
                  onLongPress: g.canTransfer || g.upgraded
                      ? () => _giftMenu(context, g, reload)
                      : null,
                ),
            ],
            ListTile(
              title: Text(
                l.xsHistory,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            if (d.stars.transactions.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(l.xsNoHistory),
              ),
            for (final t in d.stars.transactions)
              ListTile(
                key: Key('star-tx-${t.id}'),
                dense: true,
                leading: Icon(
                  t.stars >= 0
                      ? Icons.add_circle_outline
                      : Icons.remove_circle_outline,
                ),
                title: Text(
                  '${t.stars > 0 ? '+' : ''}${t.stars} ★${t.refund ? '  (${l.xsRefund})' : ''}',
                ),
                subtitle: Text(
                  '${t.kind.isEmpty ? '' : '${t.kind} · '}${m.formatShortDate(t.date)}',
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _buy(BuildContext context) async {
    final l = AppLocalizations.of(context);
    List<StarOption> options;
    try {
      options = await gateway.starOptions();
    } on Object {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l.xFailed)));
      }
      return;
    }
    if (!context.mounted) return;
    final picked = await showDialog<StarOption>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(l.xsBuy),
        children: [
          for (final o in options)
            SimpleDialogOption(
              key: Key('stars-option-${o.stars}'),
              onPressed: () => Navigator.pop(ctx, o),
              child: Text(
                '${o.stars} ★  ·  ${(o.amount / 100).toStringAsFixed(2)} ${o.currency}',
              ),
            ),
        ],
      ),
    );
    if (picked == null || !context.mounted) return;
    await openPayment(context, () => gateway.buyStarsUrl(picked));
  }

  Future<void> _giftMenu(
    BuildContext context,
    ReceivedGiftInfo g,
    Future<void> Function() reload,
  ) async {
    final l = AppLocalizations.of(context);
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (g.canTransfer)
              ListTile(
                key: const Key('gift-transfer'),
                leading: const Icon(Icons.send_outlined),
                title: Text(l.xsTransfer),
                subtitle: g.transferStars > 0
                    ? Text(l.xsTransferFee(g.transferStars))
                    : null,
                onTap: () => Navigator.pop(ctx, 'transfer'),
              ),
            if (g.upgraded)
              ListTile(
                key: const Key('gift-sell'),
                leading: const Icon(Icons.sell_outlined),
                title: Text(l.xsSell),
                subtitle: g.forSale > 0 ? Text('${g.forSale} ★') : null,
                onTap: () => Navigator.pop(ctx, 'sell'),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    if (choice == 'transfer') {
      final name = await askText(
        context,
        title: l.xsTransfer,
        hint: '@username',
      );
      if (name == null || name.isEmpty || !context.mounted) return;
      if (await runExtras(context, () => gateway.transferGift(g, name))) {
        await reload();
      }
    } else {
      final price = await askText(
        context,
        title: l.xsSell,
        initial: g.forSale > 0 ? '${g.forSale}' : '',
        hint: l.xsSellHint,
      );
      if (price == null || !context.mounted) return;
      final stars = int.tryParse(price) ?? 0;
      if (await runExtras(context, () => gateway.setGiftPrice(g, stars))) {
        await reload();
      }
    }
  }
}

/// Pick a gift (paid with your Stars) and send it to [userId].
class GiftShopPage extends StatelessWidget {
  const GiftShopPage({
    required this.gateway,
    required this.userId,
    required this.userName,
    super.key,
  });

  final TelegramExtrasGateway gateway;
  final int userId;
  final String userName;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.xsSendGiftTo(userName))),
      body: AsyncBody<List<GiftOption>>(
        load: gateway.gifts,
        builder: (context, gifts, _) => GridView.count(
          key: const Key('gift-shop'),
          crossAxisCount: 3,
          padding: const EdgeInsets.all(12),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          children: [
            for (final g in gifts)
              Card(
                child: InkWell(
                  key: Key('gift-option-${g.id}'),
                  onTap: g.soldOut
                      ? null
                      : () async {
                          final text = await askText(
                            context,
                            title: l.xsGiftNote,
                            hint: l.xsGiftNoteHint,
                          );
                          if (text == null || !context.mounted) return;
                          if (await runExtras(
                                context,
                                () =>
                                    gateway.sendGift(g.id, userId, text: text),
                              ) &&
                              context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(l.xsGiftSent)),
                            );
                            Navigator.pop(context);
                          }
                        },
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        g.emoji.isEmpty ? '🎁' : g.emoji,
                        style: const TextStyle(fontSize: 36),
                      ),
                      const SizedBox(height: 6),
                      Text(g.soldOut ? l.xsSoldOut : '${g.stars} ★'),
                      if (g.limited && !g.soldOut)
                        Text(
                          l.xsLimited,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
