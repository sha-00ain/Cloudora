import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../domain/chat/chat_export.dart';
import '../../domain/chat/link_safety.dart';
import '../../domain/chat/schedule_rules.dart';
import '../../l10n/app_localizations.dart';
import '../../app/app_scope.dart';
import '../files/file_picker_port.dart';
import 'chat_export_action.dart';
import 'chat_labels.dart';
import 'chat_picker.dart';
import 'chat_media.dart';
import 'chat_search_page.dart';
import '../../data/io/external_launcher.dart';
import '../../data/io/location_provider.dart';
import '../../data/io/text_reader.dart';
import '../../data/io/voice_recorder.dart';
import 'chat_extras.dart';
import 'conversation_controller.dart';
import 'contact_info_page.dart';
import 'download_manager.dart';
import 'downloads_page.dart';
import 'group_info_page.dart';
import 'sticker_picker.dart';
import 'scheduled_page.dart';

/// One open chat: header, messages and the composer.
class ConversationView extends StatefulWidget {
  const ConversationView({
    required this.gateway,
    required this.chat,
    required this.picker,
    this.onBack,
    this.recorder,
    this.reader,
    this.location,
    this.launcher,
    super.key,
  });

  /// Phone position; by default the system one.
  final LocationProvider? location;

  /// Opens other apps (the official Telegram app); by default the system one.
  final ExternalLauncher? launcher;

  /// Voice recorder; by default Android gets the system one, others none.
  final VoiceRecorder? recorder;

  /// Text-to-speech; by default the system voice.
  final TextReader? reader;

  final ChatGateway gateway;
  final ChatSummary chat;
  final FilePickerPort picker;
  final VoidCallback? onBack;

  @override
  State<ConversationView> createState() => _ConversationViewState();
}

class _ConversationViewState extends State<ConversationView> {
  late final VoiceRecorder? _recorder =
      widget.recorder ??
      (defaultTargetPlatform == TargetPlatform.android
          ? PlatformVoiceRecorder()
          : null);
  late final TextReader _reader = widget.reader ?? SystemTextReader();
  var _recording = false;
  LocationProvider get _location =>
      widget.location ?? const SystemLocationProvider();
  ExternalLauncher get _launcher => widget.launcher ?? const SystemLauncher();

  late final ConversationController _c = ConversationController(
    widget.gateway,
    widget.chat,
  );
  final _text = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _text.text = widget.chat.draft;
    _c.addListener(_onChanged);
    _scroll.addListener(_onScroll);
    unawaited(_c.start());
  }

  @override
  void dispose() {
    _c.removeListener(_onChanged);
    unawaited(_c.saveDraft(_text.text));
    if (_recording) unawaited(_recorder?.cancel());
    unawaited(_recorder?.dispose());
    unawaited(_reader.stop());
    _c.dispose();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    // The list is reversed: the "top" (oldest) is maxScrollExtent.
    if (_scroll.hasClients &&
        _scroll.position.pixels > _scroll.position.maxScrollExtent - 200) {
      unawaited(_c.loadOlder());
    }
  }

  void _onChanged() {
    final notice = _c.takeNotice();
    if (notice == null || !mounted) return;
    final l = AppLocalizations.of(context);
    final text = switch (notice) {
      ConversationNotice.sendFailed => l.chatSendFailed,
      ConversationNotice.deleteFailed => l.chatDeleteFailed,
      ConversationNotice.olderFailed => l.chatLoadFailed,
      ConversationNotice.editFailed => l.chatEditFailed,
      ConversationNotice.scheduleFailed => l.chatScheduleFailed,
      ConversationNotice.scheduleTooSoon => l.chatScheduleTooSoon,
      ConversationNotice.actionFailed => l.chatActionFailed,
      ConversationNotice.translateFailed => l.chatTranslateFailed,
      ConversationNotice.locationUnavailable => l.locationUnavailable,
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _send() {
    final t = _text.text;
    if (t.trim().isEmpty) return;
    _text.clear();
    unawaited(_c.sendText(t));
  }

  Future<void> _schedule() async {
    final text = _text.text;
    if (text.trim().isEmpty) return;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final now = DateTime.now();
    final first = ScheduleRules.suggest(now);
    final date = await showDatePicker(
      context: context,
      initialDate: first,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(ScheduleRules.maxLead),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(first),
    );
    if (time == null || !mounted) return;
    final at = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    final ok = await _c.schedule(text, at);
    if (!ok || !mounted) return;
    _text.clear();
    messenger.showSnackBar(
      SnackBar(
        content: Text(l.chatScheduledOk(formatScheduleTime(context, at))),
      ),
    );
  }

  Future<void> _repeat() async {
    final text = _text.text;
    if (text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).repeatNeedsText)),
      );
      return;
    }
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final now = DateTime.now();
    final first = ScheduleRules.suggest(now);
    final date = await showDatePicker(
      context: context,
      initialDate: first,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(ScheduleRules.maxLead),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(first),
    );
    if (time == null || !mounted) return;
    final rep = await askRepeat(context);
    if (rep == null || !mounted) return;
    final at = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    final done = await _c.scheduleRepeating(text, at, rep.repeat, rep.count);
    if (done == 0 || !mounted) return;
    _text.clear();
    messenger.showSnackBar(SnackBar(content: Text(l.repeatScheduledOk(done))));
  }

  Future<void> _disappearing() async {
    final l = AppLocalizations.of(context);
    final seconds = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(l.disappearingPhoto),
        children: [
          for (final (key, label, secs) in [
            ('once', l.disappearOnce, 0),
            ('5', l.disappearSeconds(5), 5),
            ('10', l.disappearSeconds(10), 10),
            ('30', l.disappearSeconds(30), 30),
          ])
            SimpleDialogOption(
              key: Key('disappear-$key'),
              onPressed: () => Navigator.pop(context, secs),
              child: Text(label),
            ),
        ],
      ),
    );
    if (seconds == null || !mounted) return;
    final paths = await widget.picker.pickFiles();
    if (paths.isEmpty) return;
    await _c.sendDisappearing(paths.first, seconds);
  }

  Future<void> _locationMenu() async {
    final l = AppLocalizations.of(context);
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('location-here'),
              leading: const Icon(Icons.my_location),
              title: Text(l.locationShareHere),
              onTap: () => Navigator.pop(context, 'here'),
            ),
            for (final (key, label, secs) in [
              ('live-15', l.locationLive15, 900),
              ('live-60', l.locationLive60, 3600),
              ('live-480', l.locationLive480, 28800),
            ])
              ListTile(
                key: Key('location-$key'),
                leading: const Icon(Icons.share_location),
                title: Text(label),
                subtitle: Text(l.locationLiveNote),
                onTap: () => Navigator.pop(context, secs.toString()),
              ),
            ListTile(
              key: const Key('location-typed'),
              leading: const Icon(Icons.edit_location_alt_outlined),
              title: Text(l.locationTyped),
              onTap: () => Navigator.pop(context, 'typed'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'here') {
      await _c.shareCurrentLocation(_location);
    } else if (choice == 'typed') {
      final input = await askLocation(context);
      if (input != null) await _c.sendLocation(input.lat, input.lng);
    } else {
      await _c.startLiveLocation(_location, int.parse(choice));
    }
  }

  Future<void> _toggleVoice() async {
    final rec = _recorder;
    if (rec == null) return;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (!_recording) {
      if (await rec.start()) {
        if (mounted) setState(() => _recording = true);
      } else {
        messenger.showSnackBar(SnackBar(content: Text(l.voiceUnavailable)));
      }
      return;
    }
    setState(() => _recording = false);
    final clip = await rec.stop();
    if (clip == null) {
      messenger.showSnackBar(SnackBar(content: Text(l.voiceTooShort)));
      return;
    }
    await _c.sendVoice(clip.path, clip.seconds);
    try {
      await File(clip.path).delete();
    } on Object {
      // Cache file; removed with the cache anyway.
    }
  }

  Future<void> _cancelVoice() async {
    await _recorder?.cancel();
    if (mounted) setState(() => _recording = false);
  }

  Future<void> _report(List<int> ids) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final ok = await runReportFlow(
        context,
        widget.gateway,
        widget.chat.id,
        messageIds: ids,
      );
      if (ok) messenger.showSnackBar(SnackBar(content: Text(l.reportThanks)));
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.chatActionFailed)));
    }
  }

  Future<void> _pickCommand() async {
    final cmd = await showModalBottomSheet<BotCommand>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final c in _c.botCommands)
              ListTile(
                key: Key('bot-cmd-${c.command}'),
                title: Text('/${c.command}'),
                subtitle: c.description.isEmpty ? null : Text(c.description),
                onTap: () => Navigator.pop(context, c),
              ),
          ],
        ),
      ),
    );
    if (cmd == null || !mounted) return;
    _text.text = '/${cmd.command} ';
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
  }

  void _openScheduled() {
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => ScheduledPage(controller: _c)),
      ),
    );
  }

  /// Tap on the photo or name: group info for groups and channels, the
  /// contact page (like Telegram) for a person.
  void _openInfo() {
    final chat = widget.chat;
    if (chat.kind == ChatKind.group || chat.kind == ChatKind.channel) {
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => GroupInfoPage(
              gateway: widget.gateway,
              chat: chat,
              onLeft: widget.onBack,
            ),
          ),
        ),
      );
    } else if (chat.kind == ChatKind.person && chat.userId != null) {
      final calls = AppScope.maybeOf(context)?.calls;
      final callee = chat.userId;
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ContactInfoPage(
              gateway: widget.gateway,
              chat: chat,
              onCall: calls == null || callee == null
                  ? null
                  : () => unawaited(calls.start(callee)),
            ),
          ),
        ),
      );
    }
  }

  Future<void> _more() async {
    final l = AppLocalizations.of(context);
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.chat.kind == ChatKind.group ||
                widget.chat.kind == ChatKind.channel)
              ListTile(
                key: const Key('chat-info'),
                leading: const Icon(Icons.info_outline),
                title: Text(l.groupInfo),
                onTap: () => Navigator.pop(context, 'info'),
              )
            else if (widget.chat.kind == ChatKind.person &&
                widget.chat.userId != null)
              ListTile(
                key: const Key('chat-info'),
                leading: const Icon(Icons.info_outline),
                title: Text(l.contactInfoTitle),
                onTap: () => Navigator.pop(context, 'info'),
              ),
            if (widget.chat.canSend)
              ListTile(
                key: const Key('chat-poll'),
                leading: const Icon(Icons.poll_outlined),
                title: Text(l.chatPoll),
                onTap: () => Navigator.pop(context, 'poll'),
              ),
            if (widget.chat.canSend)
              ListTile(
                key: const Key('chat-contact'),
                leading: const Icon(Icons.contact_page_outlined),
                title: Text(l.chatContactCard),
                onTap: () => Navigator.pop(context, 'contact'),
              ),
            if (widget.chat.canSend)
              ListTile(
                key: const Key('chat-stickers'),
                leading: const Icon(Icons.emoji_emotions_outlined),
                title: Text(l.stickersAndGifs),
                onTap: () => Navigator.pop(context, 'stickers'),
              ),
            if (widget.chat.canSend &&
                widget.chat.kind == ChatKind.person &&
                !widget.chat.secret)
              ListTile(
                key: const Key('chat-disappearing'),
                leading: const Icon(Icons.timer_outlined),
                title: Text(l.disappearingPhoto),
                subtitle: Text(l.disappearingNote),
                onTap: () => Navigator.pop(context, 'disappearing'),
              ),
            if (widget.chat.canSend)
              ListTile(
                key: const Key('chat-location'),
                leading: const Icon(Icons.location_on_outlined),
                title: Text(l.chatLocation),
                onTap: () => Navigator.pop(context, 'location'),
              ),
            if (!widget.chat.secret &&
                widget.chat.kind == ChatKind.person &&
                widget.chat.userId != null &&
                AppScope.maybeOf(context)?.calls != null)
              ListTile(
                key: const Key('chat-call-voice'),
                leading: const Icon(Icons.call),
                title: Text(l.chatCallVoice),
                onTap: () => Navigator.pop(context, 'voiceCall'),
              ),
            if (!widget.chat.secret &&
                widget.chat.kind == ChatKind.person &&
                widget.chat.userId != null &&
                AppScope.maybeOf(context)?.calls == null)
              ListTile(
                key: const Key('chat-call-telegram'),
                leading: const Icon(Icons.call_outlined),
                title: Text(l.callOpenTelegram),
                subtitle: Text(l.callOpenNote),
                onTap: () => Navigator.pop(context, 'telegramCall'),
              ),
            if (!widget.chat.secret &&
                widget.chat.kind != ChatKind.savedMessages)
              ListTile(
                key: const Key('chat-report'),
                leading: const Icon(Icons.flag_outlined),
                title: Text(l.reportChat),
                onTap: () => Navigator.pop(context, 'report'),
              ),
            if (widget.chat.canSend && !widget.chat.secret)
              ListTile(
                key: const Key('chat-repeat'),
                leading: const Icon(Icons.repeat),
                title: Text(l.chatRepeatSchedule),
                onTap: () => Navigator.pop(context, 'repeat'),
              ),
            ListTile(
              key: const Key('chat-export'),
              leading: const Icon(Icons.download_outlined),
              title: Text(l.chatExport),
              onTap: () => Navigator.pop(context, 'export'),
            ),
            if (widget.chat.kind != ChatKind.channel)
              ListTile(
                key: const Key('chat-autodelete'),
                leading: const Icon(Icons.timer_outlined),
                title: Text(l.chatAutoDelete),
                onTap: () => Navigator.pop(context, 'autodelete'),
              ),
            ListTile(
              key: const Key('chat-clear'),
              leading: const Icon(Icons.cleaning_services_outlined),
              title: Text(l.chatClearHistory),
              onTap: () => Navigator.pop(context, 'clear'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'info':
        _openInfo();
      case 'poll':
        final input = await askPoll(context);
        if (input != null) {
          await _c.sendPoll(
            input.question,
            input.options,
            anonymous: input.anonymous,
            multiple: input.multiple,
          );
        }
      case 'contact':
        final input = await askContact(context);
        if (input != null)
          await _c.sendContact(input.phone, input.first, lastName: input.last);
      case 'stickers':
        final pick = await pickStickerOrGif(context, widget.gateway);
        if (pick is PickedSticker) await _c.sendSticker(pick.sticker);
        if (pick is PickedGif) await _c.sendGif(pick.gif);
      case 'disappearing':
        await _disappearing();
      case 'location':
        await _locationMenu();
      case 'voiceCall':
        final calls = AppScope.maybeOf(context)?.calls;
        final callee = widget.chat.userId;
        if (calls != null && callee != null) await calls.start(callee);
      case 'telegramCall':
        final messenger = ScaffoldMessenger.of(context);
        final failed = l.callOpenFailed;
        final id = widget.chat.userId;
        if (id == null ||
            !await _launcher.open(Uri.parse('tg://user?id=$id'))) {
          messenger.showSnackBar(SnackBar(content: Text(failed)));
        }
      case 'report':
        await _report(const []);
      case 'repeat':
        await _repeat();
      case 'export':
        await _export();
      case 'autodelete':
        await _autoDelete();
      case 'clear':
        await _clear();
    }
  }

  Future<void> _export() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final format = await showDialog<ExportFormat>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(l.chatExport),
        children: [
          SimpleDialogOption(
            key: const Key('export-text'),
            onPressed: () => Navigator.pop(context, ExportFormat.text),
            child: Text(l.chatExportText),
          ),
          SimpleDialogOption(
            key: const Key('export-pdf'),
            onPressed: () => Navigator.pop(context, ExportFormat.pdf),
            child: Text(l.chatExportPdf),
          ),
          SimpleDialogOption(
            key: const Key('export-html'),
            onPressed: () => Navigator.pop(context, ExportFormat.html),
            child: Text(l.chatExportHtml),
          ),
        ],
      ),
    );
    if (format == null || !mounted) return;
    messenger.showSnackBar(SnackBar(content: Text(l.chatExporting)));
    try {
      final r = await ChatExportAction(
        widget.gateway,
      ).run(widget.chat.id, chatTitle(l, widget.chat), format);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            r.truncated
                ? l.chatExportCut(r.count, r.path)
                : l.chatExportDone(r.count, r.path),
          ),
        ),
      );
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.chatExportFailed)));
    }
  }

  Future<void> _autoDelete() async {
    final l = AppLocalizations.of(context);
    final options = <(String, Duration?)>[
      (l.chatAutoDeleteOff, null),
      (l.chatAutoDeleteDay, const Duration(days: 1)),
      (l.chatAutoDeleteWeek, const Duration(days: 7)),
      (l.chatAutoDeleteMonth, const Duration(days: 31)),
    ];
    final current = widget.chat.autoDeleteSeconds;
    final picked = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(l.chatAutoDelete),
        children: [
          for (var i = 0; i < options.length; i++)
            SimpleDialogOption(
              key: Key('autodelete-$i'),
              onPressed: () => Navigator.pop(context, i),
              child: Text(
                options[i].$1,
                style: TextStyle(
                  fontWeight: (options[i].$2?.inSeconds ?? 0) == current
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    await _c.setAutoDelete(options[picked].$2);
  }

  Future<void> _clear() async {
    final l = AppLocalizations.of(context);
    final everyone = widget.chat.kind == ChatKind.person;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.chatClearTitle),
        content: Text(l.chatClearBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l.cancel),
          ),
          FilledButton(
            key: const Key('clear-me'),
            onPressed: () => Navigator.pop(context, 'me'),
            child: Text(l.chatClearForMe),
          ),
          if (everyone)
            FilledButton(
              key: const Key('clear-all'),
              onPressed: () => Navigator.pop(context, 'all'),
              child: Text(l.chatClearEveryone),
            ),
        ],
      ),
    );
    if (choice == null) return;
    await _c.clearHistory(forEveryone: choice == 'all');
  }

  Future<void> _attach() async {
    final paths = await widget.picker.pickFiles();
    if (paths.isNotEmpty) await _c.sendFiles(paths);
  }

  Future<void> _saveToDrive(ChatMessage m) async {
    final a = m.attachment;
    final inbox = AppScope.of(context).driveInbox;
    if (a == null || inbox == null) return;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(SnackBar(content: Text(l.chatDownloading)));
    final path = await widget.gateway.localPath(a.fileId);
    messenger.hideCurrentSnackBar();
    if (path == null || !inbox.hasListener) {
      messenger.showSnackBar(SnackBar(content: Text(l.chatSaveFailed)));
      return;
    }
    inbox.add([path]);
    messenger.showSnackBar(SnackBar(content: Text(l.chatSavedToDrive)));
  }

  Future<void> _menu(ChatMessage m) async {
    final l = AppLocalizations.of(context);
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.chat.canSend)
              ListTile(
                leading: const Icon(Icons.reply),
                title: Text(l.chatReply),
                onTap: () => Navigator.pop(context, 'reply'),
              ),
            if (widget.chat.canSend && !widget.chat.secret)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Wrap(
                  spacing: 4,
                  children: [
                    for (final e in quickReactions)
                      InkWell(
                        key: Key('react-$e'),
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => Navigator.pop(context, 'react:$e'),
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text(e, style: const TextStyle(fontSize: 24)),
                        ),
                      ),
                  ],
                ),
              ),
            if (!widget.chat.secret)
              ListTile(
                key: const Key('msg-forward'),
                leading: const Icon(Icons.forward),
                title: Text(l.chatForward),
                onTap: () => Navigator.pop(context, 'forward'),
              ),
            if (!widget.chat.secret &&
                widget.chat.kind != ChatKind.savedMessages)
              ListTile(
                key: const Key('msg-save-saved'),
                leading: const Icon(Icons.bookmark_add_outlined),
                title: Text(l.chatSaveToSaved),
                onTap: () => Navigator.pop(context, 'saved'),
              ),
            if (m.text.trim().isNotEmpty)
              ListTile(
                key: const Key('msg-read-aloud'),
                leading: const Icon(Icons.volume_up_outlined),
                title: Text(l.chatReadAloud),
                onTap: () => Navigator.pop(context, 'speak'),
              ),
            if (!m.outgoing &&
                !widget.chat.secret &&
                widget.chat.kind != ChatKind.savedMessages)
              ListTile(
                key: const Key('msg-report'),
                leading: const Icon(Icons.flag_outlined),
                title: Text(l.reportMessage),
                onTap: () => Navigator.pop(context, 'report'),
              ),
            if (m.text.trim().isNotEmpty)
              ListTile(
                key: const Key('msg-translate'),
                leading: const Icon(Icons.translate),
                title: Text(l.chatTranslate),
                onTap: () => Navigator.pop(context, 'translate'),
              ),
            if (widget.chat.kind != ChatKind.savedMessages &&
                widget.chat.canSend &&
                !widget.chat.secret)
              ListTile(
                key: const Key('msg-pin'),
                leading: Icon(
                  m.pinned ? Icons.push_pin : Icons.push_pin_outlined,
                ),
                title: Text(m.pinned ? l.chatUnpin : l.chatPin),
                onTap: () => Navigator.pop(context, 'pin'),
              ),
            if (m.text.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.copy),
                title: Text(l.chatCopy),
                onTap: () => Navigator.pop(context, 'copy'),
              ),
            if (m.outgoing && m.kind == MessageKind.text)
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(l.chatEdit),
                onTap: () => Navigator.pop(context, 'edit'),
              ),
            if (m.attachment != null)
              ListTile(
                key: const Key('msg-download'),
                leading: const Icon(Icons.download_outlined),
                title: Text(l.downloadAction),
                onTap: () => Navigator.pop(context, 'download'),
              ),
            if (m.attachment != null && AppScope.of(context).driveInbox != null)
              ListTile(
                leading: const Icon(Icons.cloud_upload_outlined),
                title: Text(l.chatSaveToDrive),
                onTap: () => Navigator.pop(context, 'drive'),
              ),
            if (m.outgoing)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: Text(l.chatDelete),
                onTap: () => Navigator.pop(context, 'delete'),
              ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action != null && action.startsWith('react:')) {
      await _c.toggleReaction(m, action.substring(6));
      return;
    }
    switch (action) {
      case 'forward':
        final target = await pickChat(
          context,
          widget.gateway,
          exclude: widget.chat.id,
        );
        if (target == null || !mounted) return;
        final messenger = ScaffoldMessenger.of(context);
        if (await _c.forward(m, target.id)) {
          messenger.showSnackBar(
            SnackBar(content: Text(l.chatForwarded(chatTitle(l, target)))),
          );
        }
      case 'speak':
        final lang = Localizations.localeOf(context).languageCode;
        final messenger = ScaffoldMessenger.of(context);
        if (!await _reader.speak(m.text, lang)) {
          messenger.showSnackBar(
            SnackBar(content: Text(l.readAloudUnavailable)),
          );
        }
      case 'report':
        await _report([m.id]);
      case 'saved':
        final messenger = ScaffoldMessenger.of(context);
        if (await _c.saveToSaved(m)) {
          messenger.showSnackBar(SnackBar(content: Text(l.chatSavedOk)));
        }
      case 'translate':
        final lang = Localizations.localeOf(context).languageCode;
        final out = await _c.translate(m, lang);
        if (out != null && mounted) await showTranslation(context, m.text, out);
      case 'pin':
        await _c.setPinned(m, !m.pinned);
      case 'reply':
        _c.setReply(m);
      case 'copy':
        await Clipboard.setData(ClipboardData(text: m.text));
      case 'edit':
        final controller = TextEditingController(text: m.text);
        final edited = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(l.chatEdit),
            content: TextField(
              controller: controller,
              autofocus: true,
              minLines: 1,
              maxLines: 6,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(l.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, controller.text),
                child: Text(l.chatSave),
              ),
            ],
          ),
        );
        if (edited != null) await _c.editText(m, edited);
      case 'download':
        final att = m.attachment;
        if (att != null) {
          final manager = DownloadManager.of(widget.gateway);
          unawaited(manager.start(att, m.kind));
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l.downloadStarted),
              action: SnackBarAction(
                label: l.downloadsTitle,
                onPressed: () => unawaited(
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => DownloadsPage(manager: manager),
                    ),
                  ),
                ),
              ),
            ),
          );
        }
      case 'drive':
        await _saveToDrive(m);
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(l.chatDeleteTitle),
            content: Text(l.chatDeleteBody),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(l.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(l.chatDelete),
              ),
            ],
          ),
        );
        if (ok ?? false) await _c.deleteOwn(m);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) {
        return Column(
          children: [
            _Header(
              chat: widget.chat,
              gateway: widget.gateway,
              onBack: widget.onBack,
              onScheduled: widget.chat.canSend && !widget.chat.secret
                  ? _openScheduled
                  : null,
              onMore: _more,
              onInfo: _openInfo,
              onSearch: () => unawaited(
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ChatSearchPage(
                      gateway: widget.gateway,
                      chat: widget.chat,
                      onOpen: (m) =>
                          unawaited(openAttachment(context, widget.gateway, m)),
                    ),
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(child: _messages(l)),
            if (_c.replyTo != null) _replyBar(l),
            if (widget.chat.canSend) _composer(l) else _readOnly(l),
          ],
        );
      },
    );
  }

  Widget _messages(AppLocalizations l) {
    if (_c.status == ConversationStatus.loading && _c.messages.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_c.status == ConversationStatus.error && _c.messages.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l.chatLoadFailed),
            const SizedBox(height: 8),
            FilledButton(onPressed: _c.retry, child: Text(l.tryAgain)),
          ],
        ),
      );
    }
    final msgs = _c.messages;
    final group = widget.chat.kind == ChatKind.group;
    return ListView.builder(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      itemCount: msgs.length + (_c.loadingOlder ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= msgs.length) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        final index = msgs.length - 1 - i;
        final m = msgs[index];
        final prev = index > 0 ? msgs[index - 1] : null;
        final newDay = prev == null || !_sameDay(prev.date, m.date);
        return Column(
          children: [
            if (newDay)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  formatDayHeader(l, m.date),
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
            RepaintBoundary(
              child: _Bubble(
                message: m,
                gateway: widget.gateway,
                showSender: group && !m.outgoing,
                replyTo: _c.byId(m.replyToId),
                onMenu: () => unawaited(_menu(m)),
                onReact: widget.chat.canSend
                    ? (e) => unawaited(_c.toggleReaction(m, e))
                    : null,
              ),
            ),
          ],
        );
      },
    );
  }

  bool _sameDay(DateTime a, DateTime b) {
    final x = a.toLocal();
    final y = b.toLocal();
    return x.year == y.year && x.month == y.month && x.day == y.day;
  }

  Widget _replyBar(AppLocalizations l) {
    final r = _c.replyTo!;
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          const Icon(Icons.reply, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              r.text.isEmpty ? (r.attachment?.name ?? '') : r.text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            tooltip: l.cancel,
            icon: const Icon(Icons.close),
            onPressed: () => _c.setReply(null),
          ),
        ],
      ),
    );
  }

  Widget _composer(AppLocalizations l) {
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          IconButton(
            tooltip: l.chatAttach,
            icon: const Icon(Icons.attach_file),
            onPressed: () => unawaited(_attach()),
          ),
          Expanded(
            child: TextField(
              controller: _text,
              minLines: 1,
              maxLines: 5,
              textInputAction: TextInputAction.newline,
              decoration: InputDecoration(
                hintText: l.chatMessageHint,
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          if (_c.liveActive)
            IconButton(
              key: const Key('live-stop'),
              tooltip: l.locationLiveStop,
              icon: Icon(
                Icons.location_off,
                color: Theme.of(context).colorScheme.error,
              ),
              onPressed: () => unawaited(_c.stopLiveLocation()),
            ),
          if (_c.botCommands.isNotEmpty)
            IconButton(
              key: const Key('bot-commands'),
              tooltip: l.botCommands,
              icon: const Icon(Icons.terminal),
              onPressed: () => unawaited(_pickCommand()),
            ),
          if (!widget.chat.secret)
            IconButton(
              key: const Key('chat-schedule'),
              tooltip: l.chatSchedule,
              icon: const Icon(Icons.schedule_send_outlined),
              onPressed: () => unawaited(_schedule()),
            ),
          if (_recording)
            IconButton(
              key: const Key('voice-cancel'),
              tooltip: l.voiceCancel,
              icon: const Icon(Icons.delete_outline),
              onPressed: () => unawaited(_cancelVoice()),
            ),
          if (_recorder != null)
            IconButton(
              key: const Key('voice-record'),
              tooltip: _recording ? l.voiceStopSend : l.voiceRecord,
              icon: Icon(
                _recording ? Icons.stop_circle : Icons.mic_none,
                color: _recording ? Theme.of(context).colorScheme.error : null,
              ),
              onPressed: () => unawaited(_toggleVoice()),
            ),
          IconButton(
            tooltip: l.chatSend,
            icon: const Icon(Icons.send),
            onPressed: _send,
          ),
        ],
      ),
    );
  }

  Widget _readOnly(AppLocalizations l) => Padding(
    padding: const EdgeInsets.all(12),
    child: Text(l.chatReadOnly, style: Theme.of(context).textTheme.bodySmall),
  );
}

class _Header extends StatelessWidget {
  const _Header({
    required this.chat,
    required this.gateway,
    this.onBack,
    this.onSearch,
    this.onScheduled,
    this.onMore,
    this.onInfo,
  });

  final VoidCallback? onInfo;
  final ChatSummary chat;
  final ChatGateway gateway;
  final VoidCallback? onBack;
  final VoidCallback? onSearch;
  final VoidCallback? onScheduled;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Row(
        children: [
          if (onBack != null)
            IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              icon: const Icon(Icons.arrow_back),
              onPressed: onBack,
            )
          else
            const SizedBox(width: 12),
          Expanded(
            child: InkWell(
              key: const Key('chat-header-info'),
              borderRadius: BorderRadius.circular(12),
              onTap: onInfo,
              child: Row(
                children: [
                  ChatAvatar(
                    gateway: gateway,
                    title: chatTitle(l, chat),
                    fileId: chat.avatarFileId,
                    radius: 18,
                  ),
                  const SizedBox(width: 12),
                  if (chat.secret)
                    const Padding(
                      padding: EdgeInsetsDirectional.only(end: 4),
                      child: Icon(
                        Icons.lock,
                        size: 16,
                        key: Key('secret-lock'),
                      ),
                    ),
                  Expanded(
                    child: Text(
                      chatTitle(l, chat),
                      style: Theme.of(context).textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (onScheduled != null)
            IconButton(
              key: const Key('chat-scheduled'),
              tooltip: l.chatScheduledTitle,
              icon: const Icon(Icons.event_note_outlined),
              onPressed: onScheduled,
            ),
          IconButton(
            tooltip: l.chatSearchInChat,
            icon: const Icon(Icons.search),
            onPressed: onSearch,
          ),
          if (onMore != null)
            IconButton(
              key: const Key('chat-more'),
              tooltip: l.chatMore,
              icon: const Icon(Icons.more_vert),
              onPressed: onMore,
            ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.message,
    required this.gateway,
    required this.showSender,
    required this.replyTo,
    required this.onMenu,
    this.onReact,
  });

  final void Function(String emoji)? onReact;
  final ChatMessage message;
  final ChatGateway gateway;
  final bool showSender;
  final ChatMessage? replyTo;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final m = message;
    final mine = m.outgoing;
    final a = m.attachment;
    final media =
        a != null &&
        (m.kind == MessageKind.photo || m.kind == MessageKind.video);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.8 > 480
              ? 480
              : MediaQuery.sizeOf(context).width * 0.8,
        ),
        child: GestureDetector(
          // Opaque: the whole bubble (also its padding) opens the menu.
          behavior: HitTestBehavior.opaque,
          onLongPress: onMenu,
          onSecondaryTap: onMenu,
          child: Card(
            margin: const EdgeInsets.symmetric(vertical: 2),
            color: mine ? scheme.primaryContainer : scheme.surfaceContainerHigh,
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showSender)
                    Text(
                      m.senderName,
                      style: TextStyle(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  if (m.pinned)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Icon(
                        Icons.push_pin,
                        key: const Key('bubble-pinned'),
                        size: 14,
                        color: scheme.primary,
                      ),
                    ),
                  if (m.replyToId != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 4),
                      padding: const EdgeInsets.only(left: 6),
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(color: scheme.primary, width: 2),
                        ),
                      ),
                      child: Text(
                        replyTo == null
                            ? l.chatReply
                            : (replyTo!.text.isEmpty
                                  ? (replyTo!.attachment?.name ?? '')
                                  : replyTo!.text),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  if (media)
                    InkWell(
                      onTap: () =>
                          unawaited(openAttachment(context, gateway, m)),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          ChatImage(gateway: gateway, attachment: a),
                          if (m.kind == MessageKind.video)
                            const Icon(
                              Icons.play_circle_fill,
                              size: 44,
                              color: Colors.white70,
                            ),
                        ],
                      ),
                    )
                  else if (a != null)
                    InkWell(
                      onTap: () =>
                          unawaited(openAttachment(context, gateway, m)),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(_icon(m.kind)),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              a.durationSeconds > 0
                                  ? '${a.name} · ${formatDuration(a.durationSeconds)}'
                                  : a.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (m.kind == MessageKind.sticker)
                    Text(m.text.isEmpty ? l.chatSticker : m.text)
                  else if (m.kind == MessageKind.other)
                    Text(
                      l.chatUnsupported,
                      style: const TextStyle(fontStyle: FontStyle.italic),
                    ),
                  if (m.text.isNotEmpty && m.kind != MessageKind.sticker)
                    SelectableText(m.text),
                  for (final w in LinkSafety.check(m.text))
                    _Warning(
                      key: Key('link-warning-${w.risk.name}'),
                      text: switch (w.risk) {
                        LinkRisk.shortener => l.chatLinkShortener,
                        LinkRisk.ipAddress => l.chatLinkIp,
                        LinkRisk.lookalikeDomain => l.chatLinkLookalike,
                        LinkRisk.hiddenHost => l.chatLinkHidden,
                        LinkRisk.programFile => l.chatLinkProgram,
                      },
                    ),
                  if (a != null && LinkSafety.riskyFileName(a.name))
                    _Warning(
                      key: const Key('file-warning'),
                      text: l.chatFileWarning,
                    ),
                  if (m.reactions.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          for (final r in m.reactions)
                            InkWell(
                              key: Key('reaction-${r.emoji}'),
                              borderRadius: BorderRadius.circular(12),
                              onTap: onReact == null
                                  ? null
                                  : () => onReact!(r.emoji),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  color: r.mine
                                      ? scheme.primary.withValues(alpha: 0.25)
                                      : scheme.surfaceContainerHighest,
                                ),
                                child: Text('${r.emoji} ${r.count}'),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(switch (m.state) {
                      SendState.sending => l.chatSending,
                      SendState.failed => l.chatSendFailed,
                      SendState.sent => formatClock(m.date),
                    }, style: Theme.of(context).textTheme.labelSmall),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  IconData _icon(MessageKind k) => switch (k) {
    MessageKind.audio || MessageKind.voice => Icons.audiotrack,
    MessageKind.video => Icons.movie,
    _ => Icons.insert_drive_file,
  };
}

class _Warning extends StatelessWidget {
  const _Warning({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.warning_amber_rounded,
          size: 16,
          color: Theme.of(context).colorScheme.error,
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        ),
      ],
    ),
  );
}
