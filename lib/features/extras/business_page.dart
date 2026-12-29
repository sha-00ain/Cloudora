import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/chat/telegram_extras.dart';
import '../../l10n/app_localizations.dart';
import '../chat/chat_picker.dart';
import '../files/file_picker_port.dart';
import 'extras_common.dart';

/// Telegram Business: opening hours, location, greeting and away messages.
/// Telegram only accepts these from Business subscribers; its refusal is shown.
class BusinessPage extends StatelessWidget {
  const BusinessPage({required this.gateway, super.key});

  final TelegramExtrasGateway gateway;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.xbizTitle)),
      body: AsyncBody<({BusinessSettings b, List<QuickReply> replies})>(
        load: () async {
          final b = await gateway.business();
          var replies = const <QuickReply>[];
          try {
            replies = await gateway.quickReplies();
          } on Object {
            // Quick replies unavailable: greeting/away cannot be chosen.
          }
          return (b: b, replies: replies);
        },
        builder: (context, d, reload) {
          final b = d.b;
          String shortcut(int id) {
            for (final q in d.replies) {
              if (q.id == id) return '/${q.name}';
            }
            return l.xbizNone;
          }

          return ListView(
            key: const Key('business-page'),
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  l.xbizHint,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              ListTile(
                key: const Key('biz-location'),
                leading: const Icon(Icons.place_outlined),
                title: Text(l.xbizLocation),
                subtitle: Text(b.address.isEmpty ? l.xbizNone : b.address),
                onTap: () async {
                  final a = await askText(
                    context,
                    title: l.xbizLocation,
                    initial: b.address,
                    hint: l.xbizAddressHint,
                  );
                  if (a == null || !context.mounted) return;
                  if (await runExtras(
                    context,
                    () => gateway.setBusinessAddress(a),
                  )) {
                    await reload();
                  }
                },
              ),
              ListTile(
                key: const Key('biz-hours'),
                leading: const Icon(Icons.schedule),
                title: Text(l.xbizHours),
                subtitle: Text(
                  b.hours.isEmpty ? l.xbizNone : l.xbizHoursSet(b.hours.length),
                ),
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          BusinessHoursPage(gateway: gateway, current: b),
                    ),
                  );
                  await reload();
                },
              ),
              ListTile(
                key: const Key('biz-intro'),
                leading: const Icon(Icons.info_outline),
                title: Text(l.xbizIntro),
                subtitle: Text(b.intro == null ? l.xbizNone : b.intro!.title),
                onTap: () async {
                  final title = await askText(
                    context,
                    title: l.xbizIntroTitle,
                    initial: b.intro?.title ?? '',
                    hint: l.xbizIntroHint,
                  );
                  if (title == null || !context.mounted) return;
                  if (title.isEmpty) {
                    if (await runExtras(
                      context,
                      () => gateway.setBusinessIntro(null),
                    )) {
                      await reload();
                    }
                    return;
                  }
                  final message = await askText(
                    context,
                    title: l.xbizIntroMessage,
                    initial: b.intro?.message ?? '',
                    maxLines: 3,
                  );
                  if (message == null || !context.mounted) return;
                  final wantSticker = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(l.xbizIntroSticker),
                      content: Text(l.xbizIntroStickerNote),
                      actions: [
                        TextButton(
                          key: const Key('biz-intro-nosticker'),
                          onPressed: () => Navigator.pop(ctx, false),
                          child: Text(l.xbizIntroNoSticker),
                        ),
                        FilledButton(
                          key: const Key('biz-intro-sticker'),
                          onPressed: () => Navigator.pop(ctx, true),
                          child: Text(l.xbizIntroPick),
                        ),
                      ],
                    ),
                  );
                  if (wantSticker == null || !context.mounted) return;
                  final sticker = wantSticker
                      ? await (AppScope.maybeOf(context)?.filePicker ??
                                const PlatformFilePicker())
                            .pickImage()
                      : null;
                  if (!context.mounted) return;
                  if (await runExtras(
                    context,
                    () => gateway.setBusinessIntro(
                      BusinessIntro(
                        title: title,
                        message: message,
                        stickerPath: sticker,
                      ),
                    ),
                  )) {
                    await reload();
                  }
                },
              ),
              ListTile(
                key: const Key('biz-bot'),
                leading: const Icon(Icons.smart_toy_outlined),
                title: Text(l.xbizBot),
                subtitle: Text(b.bot == null ? l.xbizNone : b.bot!.name),
                onTap: () async {
                  await _editBot(context, gateway, b.bot);
                  await reload();
                },
              ),
              ListTile(
                key: const Key('biz-greeting'),
                leading: const Icon(Icons.waving_hand_outlined),
                title: Text(l.xbizGreeting),
                subtitle: Text(
                  b.greeting == null
                      ? l.xbizOff
                      : shortcut(b.greeting!.shortcutId),
                ),
                onTap: () async {
                  await _editAuto(
                    context,
                    gateway,
                    d.replies,
                    b.greeting,
                    away: false,
                  );
                  await reload();
                },
              ),
              ListTile(
                key: const Key('biz-away'),
                leading: const Icon(Icons.beach_access_outlined),
                title: Text(l.xbizAway),
                subtitle: Text(
                  b.away == null ? l.xbizOff : shortcut(b.away!.shortcutId),
                ),
                onTap: () async {
                  await _editAuto(
                    context,
                    gateway,
                    d.replies,
                    b.away,
                    away: true,
                  );
                  await reload();
                },
              ),
              if (b.chatLinks.isNotEmpty) ...[
                const Divider(),
                ListTile(
                  title: Text(
                    l.xbizLinks,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                for (final c in b.chatLinks)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.link),
                    title: Text(c.title.isEmpty ? c.link : c.title),
                    subtitle: Text(c.link),
                    trailing: Text('${c.views}'),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

Future<void> _editAuto(
  BuildContext context,
  TelegramExtrasGateway gateway,
  List<QuickReply> replies,
  BusinessAutoReply? current, {
  required bool away,
}) async {
  final l = AppLocalizations.of(context);
  final result = await showDialog<_AutoResult>(
    context: context,
    builder: (context) =>
        _AutoDialog(replies: replies, current: current, away: away),
  );
  if (result == null || !context.mounted) return;
  await runExtras(
    context,
    () => away
        ? gateway.setBusinessAway(result.value)
        : gateway.setBusinessGreeting(result.value),
  );
  if (replies.isEmpty && result.value != null && context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l.xbizNeedQuickReply)));
  }
}

Future<void> _editBot(
  BuildContext context,
  TelegramExtrasGateway gateway,
  BusinessBot? current,
) async {
  final result = await showDialog<_BotResult>(
    context: context,
    builder: (_) => _BotDialog(current: current),
  );
  if (result == null || !context.mounted) return;
  if (result.remove) {
    final id = current?.userId;
    if (id != null) {
      await runExtras(context, () => gateway.removeBusinessBot(id));
    }
    return;
  }
  await runExtras(
    context,
    () => gateway.setBusinessBot(
      username: result.username,
      audience: result.audience,
      canReply: result.canReply,
      canRead: result.canRead,
      chatIds: result.chatIds,
    ),
  );
}

class _BotResult {
  const _BotResult({
    this.remove = false,
    this.username = '',
    this.audience = BusinessAudience.everyone,
    this.canReply = true,
    this.canRead = true,
    this.chatIds = const [],
  });
  final List<int> chatIds;
  final bool remove;
  final String username;
  final BusinessAudience audience;
  final bool canReply;
  final bool canRead;
}

class _BotDialog extends StatefulWidget {
  const _BotDialog({required this.current});
  final BusinessBot? current;

  @override
  State<_BotDialog> createState() => _BotDialogState();
}

class _BotDialogState extends State<_BotDialog> {
  final _name = TextEditingController();
  late BusinessAudience _audience =
      widget.current?.audience ?? BusinessAudience.everyone;
  late final List<int> _chatIds = [...?widget.current?.chatIds];
  final Map<int, String> _titles = {};
  late bool _reply = widget.current?.canReply ?? true;
  late bool _read = widget.current?.canRead ?? true;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l.xbizBot),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.xbizBotHint, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            TextField(
              key: const Key('biz-bot-username'),
              controller: _name,
              decoration: InputDecoration(
                labelText: l.xbizBotUsername,
                prefixText: '@',
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<BusinessAudience>(
              initialValue: _audience,
              items: [
                DropdownMenuItem(
                  value: BusinessAudience.everyone,
                  child: Text(l.xbizAudEveryone),
                ),
                DropdownMenuItem(
                  value: BusinessAudience.newChats,
                  child: Text(l.xbizAudNew),
                ),
                DropdownMenuItem(
                  value: BusinessAudience.contacts,
                  child: Text(l.xbizAudContacts),
                ),
                DropdownMenuItem(
                  value: BusinessAudience.nonContacts,
                  child: Text(l.xbizAudNonContacts),
                ),
                if (AppScope.maybeOf(context)?.chatFactory != null ||
                    _audience == BusinessAudience.chosen)
                  DropdownMenuItem(
                    value: BusinessAudience.chosen,
                    child: Text(l.xbizAudChosen),
                  ),
              ],
              onChanged: (v) => setState(() => _audience = v ?? _audience),
            ),
            if (_audience == BusinessAudience.chosen)
              _ChosenChats(ids: _chatIds, titles: _titles),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.xbizBotReply),
              value: _reply,
              onChanged: (v) => setState(() => _reply = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.xbizBotRead),
              value: _read,
              onChanged: (v) => setState(() => _read = v),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.current != null)
          TextButton(
            key: const Key('biz-bot-remove'),
            onPressed: () =>
                Navigator.pop(context, const _BotResult(remove: true)),
            child: Text(l.xbizBotRemove),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          key: const Key('biz-bot-save'),
          onPressed: () {
            final name = _name.text.trim();
            if (name.isEmpty) return;
            Navigator.pop(
              context,
              _BotResult(
                username: name,
                audience: _audience,
                canReply: _reply,
                canRead: _read,
                chatIds: List.of(_chatIds),
              ),
            );
          },
          child: Text(l.saveLabel),
        ),
      ],
    );
  }
}

class _AutoResult {
  const _AutoResult(this.value);
  final BusinessAutoReply? value;
}

class _AutoDialog extends StatefulWidget {
  const _AutoDialog({
    required this.replies,
    required this.current,
    required this.away,
  });
  final List<QuickReply> replies;
  final BusinessAutoReply? current;
  final bool away;

  @override
  State<_AutoDialog> createState() => _AutoDialogState();
}

class _AutoDialogState extends State<_AutoDialog> {
  late bool _on = widget.current != null;
  late int? _shortcut =
      widget.current?.shortcutId ??
      (widget.replies.isEmpty ? null : widget.replies.first.id);
  late BusinessAudience _audience =
      widget.current?.audience ?? BusinessAudience.everyone;
  late final List<int> _chatIds = [...?widget.current?.chatIds];
  final Map<int, String> _titles = {};
  late AwaySchedule _schedule = widget.current?.schedule ?? AwaySchedule.always;
  late bool _offlineOnly = widget.current?.offlineOnly ?? false;
  late int _days = widget.current?.inactivityDays ?? 7;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(widget.away ? l.xbizAway : l.xbizGreeting),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              key: const Key('biz-auto-on'),
              contentPadding: EdgeInsets.zero,
              title: Text(l.xbizEnabled),
              value: _on,
              onChanged: (v) => setState(() => _on = v),
            ),
            if (_on) ...[
              DropdownButtonFormField<int>(
                key: const Key('biz-auto-shortcut'),
                initialValue: _shortcut,
                hint: Text(l.xbizNeedQuickReply),
                items: [
                  for (final q in widget.replies)
                    DropdownMenuItem(value: q.id, child: Text('/${q.name}')),
                ],
                onChanged: (v) => setState(() => _shortcut = v),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<BusinessAudience>(
                key: const Key('biz-auto-audience'),
                initialValue: _audience,
                items: [
                  DropdownMenuItem(
                    value: BusinessAudience.everyone,
                    child: Text(l.xbizAudEveryone),
                  ),
                  DropdownMenuItem(
                    value: BusinessAudience.newChats,
                    child: Text(l.xbizAudNew),
                  ),
                  DropdownMenuItem(
                    value: BusinessAudience.contacts,
                    child: Text(l.xbizAudContacts),
                  ),
                  DropdownMenuItem(
                    value: BusinessAudience.nonContacts,
                    child: Text(l.xbizAudNonContacts),
                  ),
                  if (AppScope.maybeOf(context)?.chatFactory != null ||
                      _audience == BusinessAudience.chosen)
                    DropdownMenuItem(
                      value: BusinessAudience.chosen,
                      child: Text(l.xbizAudChosen),
                    ),
                ],
                onChanged: (v) => setState(() => _audience = v ?? _audience),
              ),
              if (_audience == BusinessAudience.chosen)
                _ChosenChats(ids: _chatIds, titles: _titles),
              if (widget.away) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<AwaySchedule>(
                  key: const Key('biz-auto-schedule'),
                  initialValue: _schedule,
                  items: [
                    DropdownMenuItem(
                      value: AwaySchedule.always,
                      child: Text(l.xbizSchedAlways),
                    ),
                    DropdownMenuItem(
                      value: AwaySchedule.outsideHours,
                      child: Text(l.xbizSchedOutside),
                    ),
                  ],
                  onChanged: (v) => setState(() => _schedule = v ?? _schedule),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l.xbizOfflineOnly),
                  value: _offlineOnly,
                  onChanged: (v) => setState(() => _offlineOnly = v),
                ),
              ] else ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  key: const Key('biz-auto-days'),
                  initialValue: _days,
                  items: [
                    for (final d in const [7, 14, 21, 28])
                      DropdownMenuItem(value: d, child: Text(l.xbizDays(d))),
                  ],
                  onChanged: (v) => setState(() => _days = v ?? _days),
                ),
              ],
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          key: const Key('biz-auto-save'),
          onPressed: () {
            final s = _shortcut;
            Navigator.pop(
              context,
              _AutoResult(
                !_on || s == null
                    ? null
                    : BusinessAutoReply(
                        shortcutId: s,
                        audience: _audience,
                        inactivityDays: _days,
                        schedule: _schedule,
                        offlineOnly: _offlineOnly,
                        chatIds: List.of(_chatIds),
                      ),
              ),
            );
          },
          child: Text(l.saveLabel),
        ),
      ],
    );
  }
}

/// Opening hours: one interval per weekday plus the time zone.
class BusinessHoursPage extends StatefulWidget {
  const BusinessHoursPage({
    required this.gateway,
    required this.current,
    super.key,
  });

  final TelegramExtrasGateway gateway;
  final BusinessSettings current;

  @override
  State<BusinessHoursPage> createState() => _BusinessHoursPageState();
}

class _BusinessHoursPageState extends State<BusinessHoursPage> {
  static const _day = 24 * 60;
  // Per weekday (Mon=0): start/end minute inside the day, or null when closed.
  final _open = List<({int start, int end})?>.filled(7, null);
  late String _zone = widget.current.timeZoneId;
  List<TimeZoneOption> _zones = const [];

  @override
  void initState() {
    super.initState();
    for (final i in widget.current.hours) {
      final d = (i.start ~/ _day).clamp(0, 6);
      final s = i.start - d * _day;
      final e = i.end - d * _day;
      _open[d] = (start: s, end: e.clamp(1, _day));
    }
    widget.gateway
        .timeZones()
        .then((z) {
          if (!mounted) return;
          setState(() {
            _zones = z;
            if (_zone.isEmpty && z.isNotEmpty) {
              final off = DateTime.now().timeZoneOffset.inSeconds;
              _zone = z
                  .firstWhere(
                    (x) => x.offsetSeconds == off,
                    orElse: () => z.first,
                  )
                  .id;
            }
          });
        })
        .catchError((Object _) {});
  }

  String _fmt(int minute) {
    final m = minute % _day;
    return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
  }

  Future<int?> _pick(int minute) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: (minute % _day) ~/ 60, minute: minute % 60),
    );
    return t == null ? null : t.hour * 60 + t.minute;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final names = [
      l.xbizMon,
      l.xbizTue,
      l.xbizWed,
      l.xbizThu,
      l.xbizFri,
      l.xbizSat,
      l.xbizSun,
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(l.xbizHours),
        actions: [
          TextButton(
            key: const Key('biz-hours-save'),
            onPressed: () async {
              final list = <OpenInterval>[
                for (var d = 0; d < 7; d++)
                  if (_open[d] case final o?)
                    OpenInterval(d * _day + o.start, d * _day + o.end),
              ];
              if (await runExtras(
                    context,
                    () => widget.gateway.setBusinessHours(_zone, list),
                  ) &&
                  context.mounted) {
                Navigator.pop(context);
              }
            },
            child: Text(l.saveLabel),
          ),
        ],
      ),
      body: ListView(
        children: [
          if (_zones.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: DropdownButtonFormField<String>(
                key: const Key('biz-zone'),
                isExpanded: true,
                initialValue: _zones.any((z) => z.id == _zone) ? _zone : null,
                items: [
                  for (final z in _zones)
                    DropdownMenuItem(
                      value: z.id,
                      child: Text(z.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setState(() => _zone = v ?? _zone),
              ),
            ),
          for (var d = 0; d < 7; d++)
            ListTile(
              key: Key('biz-day-$d'),
              leading: Switch(
                value: _open[d] != null,
                onChanged: (v) => setState(
                  () => _open[d] = v ? (start: 9 * 60, end: 17 * 60) : null,
                ),
              ),
              title: Text(names[d]),
              subtitle: _open[d] == null
                  ? Text(l.xbizClosed)
                  : Row(
                      children: [
                        TextButton(
                          onPressed: () async {
                            final v = await _pick(_open[d]!.start);
                            if (v != null) {
                              setState(
                                () => _open[d] = (start: v, end: _open[d]!.end),
                              );
                            }
                          },
                          child: Text(_fmt(_open[d]!.start)),
                        ),
                        const Text('–'),
                        TextButton(
                          onPressed: () async {
                            final v = await _pick(_open[d]!.end);
                            if (v != null) {
                              setState(
                                () => _open[d] = (
                                  start: _open[d]!.start,
                                  end: v == 0 ? _day : v,
                                ),
                              );
                            }
                          },
                          child: Text(
                            _fmt(_open[d]!.end == _day ? 0 : _open[d]!.end),
                          ),
                        ),
                      ],
                    ),
            ),
        ],
      ),
    );
  }
}

/// The explicit list of chats a Business feature applies to.
class _ChosenChats extends StatefulWidget {
  const _ChosenChats({required this.ids, required this.titles});
  final List<int> ids;
  final Map<int, String> titles;

  @override
  State<_ChosenChats> createState() => _ChosenChatsState();
}

class _ChosenChatsState extends State<_ChosenChats> {
  Future<void> _add() async {
    final factory = AppScope.maybeOf(context)?.chatFactory;
    if (factory == null) return;
    final picked = await pickChat(context, factory());
    if (picked == null || !mounted) return;
    setState(() {
      if (!widget.ids.contains(picked.id)) widget.ids.add(picked.id);
      widget.titles[picked.id] = picked.title;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final id in widget.ids)
            InputChip(
              label: Text(widget.titles[id] ?? '#$id'),
              onDeleted: () => setState(() => widget.ids.remove(id)),
            ),
          ActionChip(
            key: const Key('biz-add-chat'),
            avatar: const Icon(Icons.add, size: 18),
            label: Text(l.xbizAddChat),
            onPressed: _add,
          ),
        ],
      ),
    );
  }
}
