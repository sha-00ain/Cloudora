import 'package:flutter/material.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../domain/chat/schedule_rules.dart';
import '../../l10n/app_localizations.dart';

/// Small input dialogs used by the chat screen: poll, contact card, repeating
/// scheduled message and the translation result.

typedef PollInput = ({
  String question,
  List<String> options,
  bool anonymous,
  bool multiple,
});

Future<PollInput?> askPoll(BuildContext context) => showDialog<PollInput>(
  context: context,
  builder: (_) => const _PollDialog(),
);

class _PollDialog extends StatefulWidget {
  const _PollDialog();

  @override
  State<_PollDialog> createState() => _PollDialogState();
}

class _PollDialogState extends State<_PollDialog> {
  final _question = TextEditingController();
  final _options = [TextEditingController(), TextEditingController()];
  var _anonymous = true;
  var _multiple = false;

  @override
  void dispose() {
    _question.dispose();
    for (final o in _options) {
      o.dispose();
    }
    super.dispose();
  }

  bool get _valid =>
      _question.text.trim().isNotEmpty &&
      _options.where((o) => o.text.trim().isNotEmpty).length >= 2;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l.chatPoll),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('poll-question'),
              controller: _question,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: l.pollQuestion),
            ),
            for (var i = 0; i < _options.length; i++)
              TextField(
                key: Key('poll-option-$i'),
                controller: _options[i],
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(labelText: l.pollOption(i + 1)),
              ),
            if (_options.length < 10)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const Key('poll-add'),
                  onPressed: () =>
                      setState(() => _options.add(TextEditingController())),
                  icon: const Icon(Icons.add),
                  label: Text(l.pollAddOption),
                ),
              ),
            SwitchListTile(
              key: const Key('poll-anonymous'),
              contentPadding: EdgeInsets.zero,
              title: Text(l.pollAnonymous),
              value: _anonymous,
              onChanged: (v) => setState(() => _anonymous = v),
            ),
            SwitchListTile(
              key: const Key('poll-multiple'),
              contentPadding: EdgeInsets.zero,
              title: Text(l.pollMultiple),
              value: _multiple,
              onChanged: (v) => setState(() => _multiple = v),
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
          key: const Key('poll-send'),
          onPressed: _valid
              ? () => Navigator.pop(context, (
                  question: _question.text.trim(),
                  options: [
                    for (final o in _options)
                      if (o.text.trim().isNotEmpty) o.text.trim(),
                  ],
                  anonymous: _anonymous,
                  multiple: _multiple,
                ))
              : null,
          child: Text(l.pollSend),
        ),
      ],
    );
  }
}

typedef ContactInput = ({String phone, String first, String last});

Future<ContactInput?> askContact(BuildContext context) =>
    showDialog<ContactInput>(
      context: context,
      builder: (_) => const _ContactDialog(),
    );

class _ContactDialog extends StatefulWidget {
  const _ContactDialog();

  @override
  State<_ContactDialog> createState() => _ContactDialogState();
}

class _ContactDialogState extends State<_ContactDialog> {
  final _phone = TextEditingController();
  final _first = TextEditingController();
  final _last = TextEditingController();

  @override
  void dispose() {
    _phone.dispose();
    _first.dispose();
    _last.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l.chatContactCard),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('contact-first'),
              controller: _first,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: l.contactFirstName),
            ),
            TextField(
              key: const Key('contact-last'),
              controller: _last,
              decoration: InputDecoration(labelText: l.contactLastName),
            ),
            TextField(
              key: const Key('contact-phone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: l.contactPhone),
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
          key: const Key('contact-send'),
          onPressed:
              _phone.text.trim().isNotEmpty && _first.text.trim().isNotEmpty
              ? () => Navigator.pop(context, (
                  phone: _phone.text.trim(),
                  first: _first.text.trim(),
                  last: _last.text.trim(),
                ))
              : null,
          child: Text(l.pollSend),
        ),
      ],
    );
  }
}

typedef RepeatInput = ({Repeat repeat, int count});

Future<RepeatInput?> askRepeat(BuildContext context) => showDialog<RepeatInput>(
  context: context,
  builder: (_) => const _RepeatDialog(),
);

class _RepeatDialog extends StatefulWidget {
  const _RepeatDialog();

  @override
  State<_RepeatDialog> createState() => _RepeatDialogState();
}

class _RepeatDialogState extends State<_RepeatDialog> {
  var _repeat = Repeat.daily;
  var _count = 5;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l.chatRepeatSchedule),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<Repeat>(
            key: const Key('repeat-kind'),
            segments: [
              ButtonSegment(value: Repeat.daily, label: Text(l.repeatDaily)),
              ButtonSegment(value: Repeat.weekly, label: Text(l.repeatWeekly)),
            ],
            selected: {_repeat},
            onSelectionChanged: (s) => setState(() => _repeat = s.first),
          ),
          const SizedBox(height: 12),
          Text(l.repeatCount(_count)),
          Slider(
            key: const Key('repeat-count'),
            min: 2,
            max: ScheduleRules.maxRepeats.toDouble(),
            divisions: ScheduleRules.maxRepeats - 2,
            value: _count.toDouble(),
            onChanged: (v) => setState(() => _count = v.round()),
          ),
          Text(l.repeatNote, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          key: const Key('repeat-go'),
          onPressed: () =>
              Navigator.pop(context, (repeat: _repeat, count: _count)),
          child: Text(l.chatSchedule),
        ),
      ],
    );
  }
}

Future<void> showTranslation(
  BuildContext context,
  String original,
  String translated,
) => showDialog<void>(
  context: context,
  builder: (context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l.chatTranslated),
      content: SingleChildScrollView(
        child: SelectableText(translated, key: const Key('translation-text')),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.closeLabel),
        ),
      ],
    );
  },
);

typedef LocationInput = ({double lat, double lng});

Future<LocationInput?> askLocation(BuildContext context) =>
    showDialog<LocationInput>(
      context: context,
      builder: (_) => const _LocationDialog(),
    );

/// Parses "23.81" style numbers; accepts a comma as decimal mark. Null when
/// not a number or outside [min]..[max].
double? parseCoordinate(String text, double min, double max) {
  final v = double.tryParse(text.trim().replaceAll(',', '.'));
  if (v == null || v.isNaN || v < min || v > max) return null;
  return v;
}

class _LocationDialog extends StatefulWidget {
  const _LocationDialog();

  @override
  State<_LocationDialog> createState() => _LocationDialogState();
}

class _LocationDialogState extends State<_LocationDialog> {
  final _lat = TextEditingController();
  final _lng = TextEditingController();

  @override
  void dispose() {
    _lat.dispose();
    _lng.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final lat = parseCoordinate(_lat.text, -90, 90);
    final lng = parseCoordinate(_lng.text, -180, 180);
    const decimal = TextInputType.numberWithOptions(
      decimal: true,
      signed: true,
    );
    return AlertDialog(
      title: Text(l.chatLocation),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('location-lat'),
            controller: _lat,
            keyboardType: decimal,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: l.locationLatitude),
          ),
          TextField(
            key: const Key('location-lng'),
            controller: _lng,
            keyboardType: decimal,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: l.locationLongitude),
          ),
          const SizedBox(height: 8),
          Text(l.locationNote, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          key: const Key('location-send'),
          onPressed: lat != null && lng != null
              ? () => Navigator.pop(context, (lat: lat, lng: lng))
              : null,
          child: Text(l.pollSend),
        ),
      ],
    );
  }
}

/// Walks through Telegram's report steps. Returns true when the report was
/// accepted, false when the user stopped, and throws when Telegram refuses.
Future<bool> runReportFlow(
  BuildContext context,
  ChatGateway gateway,
  int chatId, {
  List<int> messageIds = const [],
}) async {
  var optionId = '';
  var text = '';
  for (var step = 0; step < 8; step++) {
    final r = await gateway.report(
      chatId,
      optionId: optionId,
      messageIds: messageIds,
      text: text,
    );
    if (!context.mounted) return false;
    final l = AppLocalizations.of(context);
    switch (r.kind) {
      case ReportStepKind.done:
        return true;
      case ReportStepKind.messagesRequired:
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            content: Text(l.reportPickMessages),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(l.closeLabel),
              ),
            ],
          ),
        );
        return false;
      case ReportStepKind.options:
        final picked = await showDialog<ReportOption>(
          context: context,
          builder: (context) => SimpleDialog(
            title: Text(r.title.isEmpty ? l.reportTitle : r.title),
            children: [
              for (final o in r.options)
                SimpleDialogOption(
                  key: Key('report-option-${o.id}'),
                  onPressed: () => Navigator.pop(context, o),
                  child: Text(o.text),
                ),
            ],
          ),
        );
        if (picked == null) return false;
        optionId = picked.id;
      case ReportStepKind.textRequired:
        final controller = TextEditingController();
        final entered = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(l.reportTitle),
            content: TextField(
              key: const Key('report-text'),
              controller: controller,
              maxLines: 4,
              decoration: InputDecoration(hintText: l.reportDetails),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(l.cancel),
              ),
              FilledButton(
                key: const Key('report-text-send'),
                onPressed: () => Navigator.pop(context, controller.text.trim()),
                child: Text(l.reportSend),
              ),
            ],
          ),
        );
        controller.dispose();
        if (entered == null) return false;
        if (entered.isEmpty && !r.optional) return false;
        optionId = r.optionId;
        text = entered;
    }
  }
  return false;
}
