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
import '../settings/settings_controller.dart';
import '../../l10n/app_localizations.dart';
import '../../app/app_scope.dart';
import '../files/file_picker_port.dart';
import 'chat_export_action.dart';
import 'chat_labels.dart';
import 'chat_picker.dart';
import '../webapp/app_web_view.dart';
import '../webapp/in_app_browser_page.dart';
import '../webapp/mini_app_page.dart';
import 'chat_media.dart';
import 'formatted_text.dart';
import '../../domain/chat/text_format.dart';
import 'chat_search_page.dart';
import '../../data/io/external_launcher.dart';
import '../../domain/chat/telegram_link.dart';
import 'telegram_link_flow.dart';
import '../../data/io/location_provider.dart';
import '../../data/io/text_reader.dart';
import '../../data/io/voice_recorder.dart';
import 'chat_extras.dart';
import 'conversation_controller.dart';
import 'contact_info_page.dart';
import '../../data/io/link_share_server.dart';
import '../calls/group_call_controller.dart' show GroupOpenResult;
import '../extras/boost_page.dart';
import '../extras/extras_common.dart';
import '../extras/quick_replies_page.dart';
import '../extras/rtmp_dialog.dart';
import '../extras/saved_topics_page.dart';
import '../extras/stars_page.dart';
import '../files/link_share_dialog.dart';
import 'download_manager.dart';
import 'downloads_page.dart';
import 'group_info_page.dart';
import 'sticker_picker.dart';
import 'topics_page.dart';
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
    this.topic,
    super.key,
  });

  /// Set when the view shows one topic of a forum group.
  final ForumTopic? topic;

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

  /// Chat links (t.me/..., tg://join) open inside the app, not the browser.
  Future<bool> _handleLink(Uri uri) async {
    final link = parseTelegramLink(uri);
    if (link == null) return false;
    await openTelegramLink(context, widget.gateway, link);
    return true;
  }

  late final ConversationController _c = ConversationController(
    widget.gateway,
    widget.chat,
    sendReadReceipts: () =>
        AppScope.maybeOf(context)?.settings.ghostNoRead != true,
    noLinkPreview: () =>
        AppScope.maybeOf(context)?.settings.noLinkPreview == true,
    keepDeleted: () => AppScope.maybeOf(context)?.settings.keepDeleted == true,
    rewriteOutgoing: (t) =>
        AppScope.maybeOf(context)?.settings.applyReplacements(t) ?? t,
    topicId: widget.topic?.id ?? 0,
    autoTranslateTo: () =>
        AppScope.maybeOf(context)?.settings.autoTranslate == true
        ? Localizations.localeOf(context).languageCode
        : null,
  );
  var _forum = false;
  String? _miniApp;
  ReplyKeyboard? _kb;
  var _kbHidden = false;
  var _kbStamp = 0;
  final _text = TextEditingController();
  final _undo = UndoHistoryController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _text.text = widget.chat.draft;
    _c.addListener(_onChanged);
    _scroll.addListener(_onScroll);
    unawaited(_c.start());
    unawaited(_loadPinned());
    unawaited(_probeExtras());
    unawaited(_loadKeyboard());
  }

  /// Finds out whether this chat is a forum or a bot with a mini app.
  Future<void> _probeExtras() async {
    final chat = widget.chat;
    if (widget.topic != null || chat.secret) return;
    try {
      if (chat.kind == ChatKind.group) {
        final f = await widget.gateway.isForum(chat.id);
        if (mounted && f) setState(() => _forum = true);
      } else if (chat.kind == ChatKind.person && chat.userId != null) {
        final url = await widget.gateway.miniAppUrl(chat.id);
        if (mounted && url != null) setState(() => _miniApp = url);
      }
    } on Object {
      // Optional extras: the chat works without them.
    }
  }

  ChatMessage? _pinned;

  Future<void> _loadPinned() async {
    try {
      final p = await widget.gateway.pinnedMessage(widget.chat.id);
      if (mounted) setState(() => _pinned = p);
    } on Object {
      // No bar.
    }
  }

  Widget _pinnedBar(AppLocalizations l) {
    final p = _pinned;
    if (p == null) return const SizedBox.shrink();
    final text = p.text.isNotEmpty ? p.text : (p.attachment?.name ?? '');
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: InkWell(
        key: const Key('pinned-bar'),
        onTap: () => unawaited(
          showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(l.chatPinned),
              content: SingleChildScrollView(child: SelectableText(text)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(l.closeLabel),
                ),
              ],
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              Icon(
                Icons.push_pin,
                size: 16,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _inlineTimer?.cancel();
    _c.removeListener(_onChanged);
    _undo.dispose();
    unawaited(_c.saveDraft(_text.text));
    if (_recording) unawaited(_recorder?.cancel());
    unawaited(_recorder?.dispose());
    unawaited(_reader.stop());
    _c.dispose();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool _showJump = false;

  void _onScroll() {
    if (_scroll.hasClients) {
      final far = _scroll.position.pixels > 400;
      if (far != _showJump) setState(() => _showJump = far);
    }
    // The list is reversed: the "top" (oldest) is maxScrollExtent.
    if (_scroll.hasClients &&
        _scroll.position.pixels > _scroll.position.maxScrollExtent - 200) {
      unawaited(_c.loadOlder());
    }
  }

  Future<void> _loadKeyboard() async {
    final chat = widget.chat;
    if (chat.secret || chat.kind == ChatKind.channel) return;
    try {
      final k = await widget.gateway.replyKeyboard(chat.id);
      if (mounted) {
        setState(() {
          _kb = k;
          _kbHidden = false;
        });
      }
    } on Object {
      // keyboards are optional
    }
  }

  Future<void> _pressKey(KeyboardButton k) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final bot = widget.chat.userId ?? widget.chat.id;
    switch (k.kind) {
      case KeyboardButtonKind.text:
        await _c.sendText(k.text);
      case KeyboardButtonKind.phone:
        final ok = await widget.gateway.shareMyPhone(bot);
        if (!ok) {
          messenger.showSnackBar(SnackBar(content: Text(l.botButtonFailed)));
        }
      case KeyboardButtonKind.location:
        await _c.shareCurrentLocation(_location);
      case KeyboardButtonKind.webApp:
        await _openMiniApp(bot, k.url, k.text, buttonText: k.text);
      case KeyboardButtonKind.other:
        messenger.showSnackBar(SnackBar(content: Text(l.botKeyUnsupported)));
        return;
    }
    if (_kb?.oneTime == true && mounted) setState(() => _kbHidden = true);
  }

  Widget _keyboardBar(AppLocalizations l) {
    final kb = _kb!;
    if (_kbHidden) {
      return Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          key: const Key('kb-show'),
          onPressed: () => setState(() => _kbHidden = false),
          icon: const Icon(Icons.keyboard_alt_outlined),
          label: Text(l.botKeyShow),
        ),
      );
    }
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 240),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: ListView(
                key: const Key('reply-keyboard'),
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                children: [
                  for (var r = 0; r < kb.rows.length; r++)
                    Row(
                      children: [
                        for (var c = 0; c < kb.rows[r].length; c++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(2),
                              child: OutlinedButton(
                                key: Key('kb-$r-$c'),
                                onPressed: () =>
                                    unawaited(_pressKey(kb.rows[r][c])),
                                child: Text(
                                  kb.rows[r][c].text,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
            TextButton.icon(
              key: const Key('kb-hide'),
              onPressed: () => setState(() => _kbHidden = true),
              icon: const Icon(Icons.keyboard_hide_outlined),
              label: Text(l.botKeyHide),
            ),
          ],
        ),
      ),
    );
  }

  void _onChanged() {
    final stamp = Object.hash(
      _c.messages.length,
      _c.messages.firstOrNull?.id,
      _c.messages.lastOrNull?.id,
    );
    if (stamp != _kbStamp) {
      final first = _kbStamp == 0;
      _kbStamp = stamp;
      if (!first) unawaited(_loadKeyboard());
    }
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

  Future<void> _openMiniApp(
    int botUserId,
    String url,
    String title, {
    String buttonText = '',
  }) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final theme = miniAppTheme(Theme.of(context).colorScheme);
    final session = await widget.gateway.openWebApp(
      widget.chat.id,
      botUserId,
      url,
      title,
      theme,
    );
    if (session == null || !AppWebView.supported) {
      messenger.showSnackBar(SnackBar(content: Text(l.miniAppFailed)));
      return;
    }
    await nav.push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => MiniAppPage(
          session: session,
          gateway: widget.gateway,
          botId: botUserId,
          theme: theme,
          buttonText: buttonText,
          pickChat: (ctx) => pickChat(ctx, widget.gateway),
        ),
      ),
    );
  }

  Future<void> _pressButton(ChatMessage m, BotButton b) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    switch (b.kind) {
      case BotButtonKind.url:
        final uri = Uri.tryParse(b.data);
        if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
          await _launcher.open(uri);
        }
      case BotButtonKind.copy:
        await Clipboard.setData(ClipboardData(text: b.data));
        messenger.showSnackBar(SnackBar(content: Text(l.botButtonCopied)));
      case BotButtonKind.webApp:
        final bot = m.senderUserId;
        if (bot != null) await _openMiniApp(bot, b.data, m.senderName);
      case BotButtonKind.callback:
        final a = await widget.gateway.pressBotButton(m, b);
        if (!mounted) return;
        if (a == null) {
          messenger.showSnackBar(SnackBar(content: Text(l.botButtonFailed)));
        } else if (a.url.isNotEmpty) {
          final uri = Uri.tryParse(a.url);
          if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
            await _launcher.open(uri);
          }
        } else if (a.text.isNotEmpty) {
          if (a.alert) {
            await showDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                content: Text(a.text),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(l.closeLabel),
                  ),
                ],
              ),
            );
          } else {
            messenger.showSnackBar(SnackBar(content: Text(a.text)));
          }
        }
      case BotButtonKind.buy:
        await _buy(m);
      case BotButtonKind.switchInline:
        final bot = m.senderUserId;
        final name = bot == null ? null : await widget.gateway.usernameOf(bot);
        if (name == null || !mounted) return;
        _text.text = '@$name ${b.data}';
        _text.selection = TextSelection.collapsed(offset: _text.text.length);
        _updateInline(_text.text);
      case BotButtonKind.other:
        break;
    }
  }

  String _price(PaymentOffer o) => o.isStars
      ? '${o.total} \u2605'
      : '${(o.total / 100).toStringAsFixed(2)} ${o.currency}';

  Future<void> _buy(ChatMessage m) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final offer = await widget.gateway.paymentOffer(m);
    if (!mounted) return;
    if (offer == null || (!offer.isStars && offer.providerUrl.isEmpty)) {
      messenger.showSnackBar(SnackBar(content: Text(l.payUnsupported)));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(offer.title),
        content: Text('${offer.description}\n\n${_price(offer)}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            key: const Key('pay-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              offer.isStars ? l.payNow(_price(offer)) : l.payContinue,
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (offer.isStars) {
      final done = await widget.gateway.payWithStars(m, offer);
      messenger.showSnackBar(
        SnackBar(content: Text(done ? l.paySuccess : l.payFailed)),
      );
    } else {
      await nav.push<void>(
        MaterialPageRoute(
          builder: (_) =>
              InAppBrowserPage(url: offer.providerUrl, title: offer.title),
        ),
      );
    }
  }

  Future<void> _openComments(ChatMessage m) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final picker = widget.picker;
    final found = await widget.gateway.commentThread(m.chatId, m.id);
    if (found == null) {
      messenger.showSnackBar(SnackBar(content: Text(l.commentsUnavailable)));
      return;
    }
    await nav.push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          body: SafeArea(
            child: ConversationView(
              key: ValueKey('comments-${m.id}'),
              gateway: widget.gateway,
              chat: found.chat,
              topic: found.topic,
              picker: picker,
              onBack: () => Navigator.of(context).pop(),
            ),
          ),
        ),
      ),
    );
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

  final _moreKey = GlobalKey();

  PopupMenuItem<String> _menuItem(
    Key key,
    Icon icon,
    String title,
    String value, {
    String? subtitle,
  }) => PopupMenuItem<String>(
    key: key,
    value: value,
    child: Row(
      children: [
        icon,
        const SizedBox(width: 14),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title),
              if (subtitle != null)
                Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ],
    ),
  );

  Future<void> _more() async {
    final l = AppLocalizations.of(context);
    final box = _moreKey.currentContext?.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final anchor = box == null
        ? RelativeRect.fromLTRB(overlay.size.width - 8, 56, 8, 0)
        : RelativeRect.fromRect(
            box.localToGlobal(Offset.zero, ancestor: overlay) & box.size,
            Offset.zero & overlay.size,
          );
    final action = await showMenu<String>(
      context: context,
      position: anchor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      items: [
        if (widget.chat.kind == ChatKind.group ||
            widget.chat.kind == ChatKind.channel)
          _menuItem(
            const Key('chat-info'),
            const Icon(Icons.info_outline),
            l.groupInfo,
            'info',
          )
        else if (widget.chat.kind == ChatKind.person &&
            widget.chat.userId != null)
          _menuItem(
            const Key('chat-info'),
            const Icon(Icons.info_outline),
            l.contactInfoTitle,
            'info',
          ),
        _menuItem(
          const Key('chat-stats'),
          const Icon(Icons.bar_chart),
          l.chatStats,
          'stats',
        ),
        if (_forum)
          _menuItem(
            const Key('chat-topics'),
            const Icon(Icons.forum_outlined),
            l.topicsTitle,
            'topics',
          ),
        if (_miniApp != null)
          _menuItem(
            const Key('chat-miniapp'),
            const Icon(Icons.apps),
            l.miniAppOpen,
            'miniapp',
          ),
        if (widget.chat.canSend)
          _menuItem(
            const Key('chat-poll'),
            const Icon(Icons.poll_outlined),
            l.chatPoll,
            'poll',
          ),
        if (widget.chat.canSend)
          _menuItem(
            const Key('chat-contact'),
            const Icon(Icons.contact_page_outlined),
            l.chatContactCard,
            'contact',
          ),
        if (widget.chat.canSend)
          _menuItem(
            const Key('chat-stickers'),
            const Icon(Icons.emoji_emotions_outlined),
            l.stickersAndGifs,
            'stickers',
          ),
        if (widget.chat.canSend &&
            widget.chat.kind == ChatKind.person &&
            !widget.chat.secret)
          _menuItem(
            const Key('chat-disappearing'),
            const Icon(Icons.timer_outlined),
            l.disappearingPhoto,
            'disappearing',
            subtitle: l.disappearingNote,
          ),
        if (widget.chat.canSend)
          _menuItem(
            const Key('chat-location'),
            const Icon(Icons.location_on_outlined),
            l.chatLocation,
            'location',
          ),
        if (!widget.chat.secret &&
            widget.chat.kind == ChatKind.person &&
            widget.chat.userId != null &&
            AppScope.maybeOf(context)?.calls != null)
          _menuItem(
            const Key('chat-call-voice'),
            const Icon(Icons.call),
            l.chatCallVoice,
            'voiceCall',
          ),
        if (!widget.chat.secret &&
            widget.chat.kind == ChatKind.person &&
            widget.chat.userId != null &&
            AppScope.maybeOf(context)?.calls != null)
          _menuItem(
            const Key('chat-call-video'),
            const Icon(Icons.videocam),
            l.chatCallVideo,
            'videoCall',
          ),
        if (!widget.chat.secret &&
            widget.chat.kind == ChatKind.person &&
            widget.chat.userId != null &&
            AppScope.maybeOf(context)?.calls == null)
          _menuItem(
            const Key('chat-call-telegram'),
            const Icon(Icons.call_outlined),
            l.callOpenTelegram,
            'telegramCall',
            subtitle: l.callOpenNote,
          ),
        if ((widget.chat.kind == ChatKind.group ||
                widget.chat.kind == ChatKind.channel) &&
            AppScope.maybeOf(context)?.calls?.group != null)
          _menuItem(
            const Key('chat-voice-chat'),
            const Icon(Icons.record_voice_over_outlined),
            l.groupCallJoin,
            'voiceChat',
          ),
        if (AppScope.maybeOf(context)?.extrasFactory != null) ...[
          if (widget.chat.canSend &&
              widget.chat.kind == ChatKind.person &&
              !widget.chat.secret)
            _menuItem(
              const Key('chat-quick-reply'),
              const Icon(Icons.bolt_outlined),
              l.xqrSend,
              'quickReply',
            ),
          if (widget.chat.kind == ChatKind.savedMessages)
            _menuItem(
              const Key('chat-saved-topics'),
              const Icon(Icons.bookmarks_outlined),
              l.xstTitle,
              'savedTopics',
            ),
          if (widget.chat.kind == ChatKind.group ||
              widget.chat.kind == ChatKind.channel) ...[
            _menuItem(
              const Key('chat-boost'),
              const Icon(Icons.rocket_launch_outlined),
              l.xbTitle,
              'boost',
            ),
            _menuItem(
              const Key('chat-rtmp'),
              const Icon(Icons.live_tv_outlined),
              l.xrtmpTitle,
              'rtmp',
            ),
          ],
          if (widget.chat.kind == ChatKind.person &&
              widget.chat.userId != null &&
              !widget.chat.secret)
            _menuItem(
              const Key('chat-gift'),
              const Icon(Icons.card_giftcard),
              l.xsSendGift,
              'gift',
            ),
        ],
        if (!widget.chat.secret &&
            widget.chat.canSend &&
            widget.chat.kind != ChatKind.savedMessages)
          _menuItem(
            const Key('chat-meet'),
            const Icon(Icons.videocam_outlined),
            l.meetStart,
            'meet',
            subtitle: l.meetNote,
          ),
        if (!widget.chat.secret && widget.chat.kind != ChatKind.savedMessages)
          _menuItem(
            const Key('chat-report'),
            const Icon(Icons.flag_outlined),
            l.reportChat,
            'report',
          ),
        if (widget.chat.canSend && !widget.chat.secret)
          _menuItem(
            const Key('chat-repeat'),
            const Icon(Icons.repeat),
            l.chatRepeatSchedule,
            'repeat',
          ),
        _menuItem(
          const Key('chat-export'),
          const Icon(Icons.download_outlined),
          l.chatExport,
          'export',
        ),
        if (widget.chat.kind != ChatKind.channel)
          _menuItem(
            const Key('chat-autodelete'),
            const Icon(Icons.timer_outlined),
            l.chatAutoDelete,
            'autodelete',
          ),
        _menuItem(
          const Key('chat-clear'),
          const Icon(Icons.cleaning_services_outlined),
          l.chatClearHistory,
          'clear',
        ),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case 'info':
        _openInfo();
      case 'stats':
        final st = _c.stats();
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(l.chatStats),
            content: Column(
              key: const Key('stats-body'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.statsLoaded(st.total)),
                Text(l.statsMine(st.mine)),
                Text(l.statsTheirs(st.total - st.mine)),
                Text(l.statsMedia(st.media)),
                Text(l.statsWords(st.words)),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(l.closeLabel),
              ),
            ],
          ),
        );
      case 'topics':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => TopicsPage(
              gateway: widget.gateway,
              chat: widget.chat,
              picker: widget.picker,
            ),
          ),
        );
      case 'miniapp':
        final url = _miniApp;
        final botId = widget.chat.userId;
        if (url != null && botId != null) {
          await _openMiniApp(botId, url, widget.chat.title);
        }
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
        if (input != null) {
          await _c.sendContact(input.phone, input.first, lastName: input.last);
        }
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
      case 'voiceChat':
        final group = AppScope.maybeOf(context)?.calls?.group;
        if (group == null) return;
        final messenger = ScaffoldMessenger.of(context);
        final result = await group.open(widget.chat.id);
        if (result == GroupOpenResult.noVoiceChat) {
          if (!context.mounted) return;
          final start = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(l.groupCallNoneTitle),
              content: Text(l.groupCallNoneBody),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(l.cancel),
                ),
                FilledButton(
                  key: const Key('group-call-start'),
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(l.groupCallStart),
                ),
              ],
            ),
          );
          if (start == true) {
            if (await group.startNew(widget.chat.id) ==
                GroupOpenResult.failed) {
              messenger.showSnackBar(
                SnackBar(content: Text(l.groupCallStartFailed)),
              );
            }
          }
        }
      case 'quickReply':
        final x = extrasOf(context);
        if (x != null) await showQuickReplyPicker(context, x, widget.chat.id);
      case 'savedTopics':
        final x = extrasOf(context);
        if (x != null) {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SavedTopicsPage(gateway: x),
            ),
          );
        }
      case 'boost':
        final x = extrasOf(context);
        if (x != null) {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => BoostPage(
                gateway: x,
                chatId: widget.chat.id,
                title: widget.chat.title,
              ),
            ),
          );
        }
      case 'rtmp':
        final x = extrasOf(context);
        if (x != null) await showRtmpInfo(context, x, widget.chat.id);
      case 'gift':
        final x = extrasOf(context);
        final uid = widget.chat.userId;
        if (x != null && uid != null) {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => GiftShopPage(
                gateway: x,
                userId: uid,
                userName: widget.chat.title,
              ),
            ),
          );
        }
      case 'videoCall':
        final calls = AppScope.maybeOf(context)?.calls;
        final callee = widget.chat.userId;
        if (calls != null && callee != null) {
          await calls.start(callee, video: true);
        }
      case 'meet':
        // Video and group calls without Telegram's call engine: a private
        // Jitsi room (end-to-end encrypted in the browser, works on every
        // device). The room link is sent to the chat and opened here.
        final room =
            'Cloudora-${LinkShareServer.newToken().replaceAll(RegExp('[^A-Za-z0-9]'), '')}';
        final url = 'https://meet.jit.si/$room';
        await _c.sendText(l.meetMessage(url));
        await _launcher.open(Uri.parse(url));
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

  bool _selectMode = false;
  final _selected = <int>{};

  List<ChatMessage> get _selectedMessages => [
    for (final m in _c.messages)
      if (_selected.contains(m.id)) m,
  ];

  void _exitSelect() => setState(() {
    _selectMode = false;
    _selected.clear();
  });

  /// Asks how to delete [items]: for everyone (only when all are the user's
  /// own) or just for this account.
  Future<void> _deleteMessages(List<ChatMessage> items) async {
    if (items.isEmpty) return;
    final l = AppLocalizations.of(context);
    final canRevoke = items.every((m) => m.outgoing);
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          items.length == 1
              ? l.chatDeleteTitle
              : l.chatDeleteManyTitle(items.length),
        ),
        content: Text(canRevoke ? l.chatDeleteBody : l.chatDeleteOnlyMeBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l.cancel),
          ),
          TextButton(
            key: const Key('msg-delete-me'),
            onPressed: () => Navigator.pop(context, 'me'),
            child: Text(l.chatDeleteForMe),
          ),
          if (canRevoke)
            FilledButton(
              key: const Key('msg-delete-all'),
              onPressed: () => Navigator.pop(context, 'all'),
              child: Text(l.chatDelete),
            ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    final ok = await _c.deleteMessages(items, revoke: choice == 'all');
    if (ok && _selectMode) _exitSelect();
  }

  Future<void> _forwardSelected() async {
    final l = AppLocalizations.of(context);
    final items = _selectedMessages;
    if (items.isEmpty) return;
    final target = await pickChat(
      context,
      widget.gateway,
      exclude: widget.chat.id,
    );
    if (target == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.gateway.forward(widget.chat.id, [
        for (final m in items) m.id,
      ], target.id);
      messenger.showSnackBar(
        SnackBar(content: Text(l.chatForwarded(chatTitle(l, target)))),
      );
      _exitSelect();
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.chatActionFailed)));
    }
  }

  /// Puts the selected messages, oldest first, into the input field as one
  /// message to edit and send.
  void _combineSelected() {
    final text = [
      for (final m in _selectedMessages)
        if (m.text.trim().isNotEmpty) m.text.trim(),
    ].join('\n');
    if (text.isEmpty) return;
    final current = _text.text;
    _text.text = current.isEmpty ? text : '$current\n$text';
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
    _exitSelect();
  }

  Future<void> _copySelected() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final text = [
      for (final m in _selectedMessages)
        if (m.text.trim().isNotEmpty) m.text,
    ].join('\n');
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    messenger.showSnackBar(SnackBar(content: Text(l.contactCopied)));
    _exitSelect();
  }

  Widget _selectionBar(AppLocalizations l) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerHigh,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          children: [
            IconButton(
              key: const Key('select-close'),
              tooltip: l.cancel,
              icon: const Icon(Icons.close),
              onPressed: _exitSelect,
            ),
            Expanded(
              child: Text(
                l.chatSelectedCount(_selected.length),
                key: const Key('select-count'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            IconButton(
              key: const Key('select-copy'),
              tooltip: l.chatCopy,
              icon: const Icon(Icons.copy_outlined),
              onPressed: _selected.isEmpty
                  ? null
                  : () => unawaited(_copySelected()),
            ),
            IconButton(
              key: const Key('select-combine'),
              tooltip: l.chatCombine,
              icon: const Icon(Icons.merge_type),
              onPressed: _selected.isEmpty ? null : _combineSelected,
            ),
            if (!widget.chat.secret)
              IconButton(
                key: const Key('select-forward'),
                tooltip: l.chatForward,
                icon: const Icon(Icons.forward),
                onPressed: _selected.isEmpty
                    ? null
                    : () => unawaited(_forwardSelected()),
              ),
            IconButton(
              key: const Key('select-delete'),
              tooltip: l.chatDelete,
              icon: const Icon(Icons.delete_outline),
              onPressed: _selected.isEmpty
                  ? null
                  : () => unawaited(_deleteMessages(_selectedMessages)),
            ),
          ],
        ),
      ),
    ),
  );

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
            if (m.kind == MessageKind.voice)
              ListTile(
                key: const Key('msg-transcribe'),
                leading: const Icon(Icons.subtitles_outlined),
                title: Text(l.transcribe),
                onTap: () => Navigator.pop(context, 'transcribe'),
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
            ListTile(
              key: const Key('msg-details'),
              leading: const Icon(Icons.info_outline),
              title: Text(l.msgDetails),
              onTap: () => Navigator.pop(context, 'details'),
            ),
            if (!widget.chat.secret)
              ListTile(
                key: const Key('msg-copy-link'),
                leading: const Icon(Icons.tag),
                title: Text(l.msgCopyLink),
                onTap: () => Navigator.pop(context, 'copyLink'),
              ),
            if (m.attachment != null && !widget.chat.secret)
              ListTile(
                key: const Key('msg-share-link'),
                leading: const Icon(Icons.link),
                title: Text(l.linkMenu),
                onTap: () => Navigator.pop(context, 'link'),
              ),
            if (m.attachment != null && AppScope.of(context).driveInbox != null)
              ListTile(
                leading: const Icon(Icons.cloud_upload_outlined),
                title: Text(l.chatSaveToDrive),
                onTap: () => Navigator.pop(context, 'drive'),
              ),
            if (!widget.chat.secret)
              ListTile(
                key: const Key('msg-forward-copy'),
                leading: const Icon(Icons.shortcut),
                title: Text(l.chatForwardCopy),
                onTap: () => Navigator.pop(context, 'forwardCopy'),
              ),
            ListTile(
              key: const Key('msg-select'),
              leading: const Icon(Icons.check_circle_outline),
              title: Text(l.chatSelect),
              onTap: () => Navigator.pop(context, 'select'),
            ),
            ListTile(
              key: const Key('msg-delete'),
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
      case 'link':
        final a = m.attachment;
        if (a == null) return;
        await showLinkShare(
          context,
          name: a.name,
          size: a.size,
          open: () => widget.gateway.openShare(a),
        );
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
      case 'forwardCopy':
        final target = await pickChat(
          context,
          widget.gateway,
          exclude: widget.chat.id,
        );
        if (target == null || !mounted) return;
        final messenger = ScaffoldMessenger.of(context);
        if (await _c.forward(m, target.id, asCopy: true)) {
          messenger.showSnackBar(
            SnackBar(content: Text(l.chatForwarded(chatTitle(l, target)))),
          );
        }
      case 'transcribe':
        final messenger = ScaffoldMessenger.of(context);
        messenger.showSnackBar(SnackBar(content: Text(l.transcribing)));
        final String? text = await widget.gateway
            .transcribe(m)
            .catchError((Object _) => null);
        messenger.hideCurrentSnackBar();
        if (!mounted) return;
        if (text == null || text.isEmpty) {
          messenger.showSnackBar(
            SnackBar(content: Text(l.transcribeUnavailable)),
          );
        } else {
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(l.transcribe),
              content: SelectableText(text, key: const Key('transcript-text')),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(l.closeLabel),
                ),
              ],
            ),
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
        unawaited(_loadPinned());
      case 'reply':
        _c.setReply(m);
      case 'details':
        if (!context.mounted) return;
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(l.msgDetails),
            content: SelectableText(
              [
                '${l.msgDetailsId}: ${m.id}',
                '${l.msgDetailsChat}: ${m.chatId}',
                '${l.msgDetailsFrom}: ${m.senderName}',
                '${l.msgDetailsDate}: ${m.date.toLocal()}',
                if (m.edited) l.msgDetailsEdited,
                if (m.forwardedFrom != null)
                  '${l.msgDetailsForwarded}: ${m.forwardedFrom}',
                if (m.attachment != null)
                  '${l.msgDetailsFile}: ${m.attachment!.name} (${m.attachment!.size} B)',
              ].join('\n'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(l.linkDone),
              ),
            ],
          ),
        );
      case 'copyLink':
        final link = await _c.gateway.messageLink(m.chatId, m.id);
        if (!context.mounted) return;
        if (link == null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(l.msgLinkUnavailable)));
        } else {
          await Clipboard.setData(ClipboardData(text: link));
          if (context.mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(l.linkCopied)));
          }
        }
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
      case 'select':
        setState(() {
          _selectMode = true;
          _selected
            ..clear()
            ..add(m.id);
        });
      case 'delete':
        await _deleteMessages([m]);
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
              moreKey: _moreKey,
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
            if (widget.topic != null)
              Container(
                key: const Key('topic-banner'),
                width: double.infinity,
                color: Theme.of(context).colorScheme.secondaryContainer,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: Text(
                  '${l.topicLabel}: ${widget.topic!.title}',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
            _pinnedBar(l),
            Expanded(child: _messages(l)),
            if (_selectMode)
              _selectionBar(l)
            else ...[
              if (_mentions.isNotEmpty) _mentionBar(),
              if (_inlineResults.isNotEmpty) _inlineBar(),
              if (_kb != null && widget.chat.canSend) _keyboardBar(l),
              if (_c.replyTo != null) _replyBar(l),
              if (widget.chat.canSend) _composer(l) else _readOnly(l),
            ],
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
    final settings = AppScope.maybeOf(context)?.settings;
    final bg = settings == null || settings.chatBackground == 0
        ? null
        : Color(SettingsController.chatBackgrounds[settings.chatBackground]);
    return Stack(
      children: [
        if (bg != null)
          Positioned.fill(
            child: ColoredBox(key: const Key('chat-bg'), color: bg),
          ),
        _messageList(l, msgs, group),
        if (_showJump)
          Positioned(
            right: 12,
            bottom: 12,
            child: FloatingActionButton.small(
              key: const Key('jump-to-latest'),
              tooltip: l.chatJumpLatest,
              onPressed: () => unawaited(
                _scroll.animateTo(
                  0,
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOut,
                ),
              ),
              child: const Icon(Icons.keyboard_arrow_down),
            ),
          ),
      ],
    );
  }

  Widget _messageList(AppLocalizations l, List<ChatMessage> msgs, bool group) {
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
              child: _selectable(
                m,
                _Bubble(
                  message: m,
                  gateway: widget.gateway,
                  showSender: group && !m.outgoing,
                  replyTo: _c.byId(m.replyToId),
                  translation: _c.translations[m.id],
                  deleted: _c.deletedIds.contains(m.id),
                  launcher: _launcher,
                  onLink: _handleLink,
                  onMenu: () => unawaited(_menu(m)),
                  onOpenMedia: () => unawaited(
                    openAttachment(
                      context,
                      widget.gateway,
                      m,
                      siblings: _c.messages,
                    ),
                  ),
                  onReact: widget.chat.canSend
                      ? (e) => unawaited(_c.toggleReaction(m, e))
                      : null,
                  onComments: widget.chat.kind == ChatKind.channel
                      ? () => unawaited(_openComments(m))
                      : null,
                  onButton: (b) => unawaited(_pressButton(m, b)),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// In selection mode a tap anywhere on a message ticks or unticks it.
  Widget _selectable(ChatMessage m, Widget bubble) {
    if (!_selectMode) {
      if (!widget.chat.canSend) return bubble;
      final settings = AppScope.maybeOf(context)?.settings;
      final touch =
          defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS;
      final invert = settings?.invertSwipe == true;
      final doubleTap = settings?.doubleTapReply == true;
      if (!touch && !doubleTap) return bubble;
      // Swipe a message to reply, like Telegram; double-tap if switched on.
      return GestureDetector(
        key: Key('swipe-${m.id}'),
        onDoubleTap: doubleTap ? () => _c.setReply(m) : null,
        onHorizontalDragEnd: touch
            ? (d) {
                final v = d.primaryVelocity ?? 0;
                if (invert ? v < -500 : v > 500) _c.setReply(m);
              }
            : null,
        child: bubble,
      );
    }
    final on = _selected.contains(m.id);
    return GestureDetector(
      key: Key('select-${m.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() {
        if (on) {
          _selected.remove(m.id);
        } else {
          _selected.add(m.id);
        }
      }),
      child: Stack(
        children: [
          IgnorePointer(child: bubble),
          Positioned(
            right: 8,
            top: 8,
            child: Icon(
              on ? Icons.check_circle : Icons.radio_button_unchecked,
              color: on
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.outline,
            ),
          ),
        ],
      ),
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

  DateTime? _lastTyping;
  List<ChatMember> _mentions = const [];
  int _mentionToken = 0;

  static final _mentionAtEnd = RegExp(r'(?:^|\s)@(\w*)$');

  /// While typing "@na" in a group, offers matching members.
  static final _inlineQuery = RegExp(
    r'^@([A-Za-z0-9_]{3,32}) (.*)$',
    dotAll: true,
  );
  List<InlineResult> _inlineResults = const [];
  String _inlineQueryId = '';
  Timer? _inlineTimer;
  int _inlineToken = 0;

  /// `@bot something` asks that inline bot for results (shown above the composer).
  void _updateInline(String value) {
    final m = _inlineQuery.firstMatch(value);
    final token = ++_inlineToken;
    _inlineTimer?.cancel();
    if (m == null || widget.chat.secret) {
      if (_inlineResults.isNotEmpty) setState(() => _inlineResults = const []);
      return;
    }
    final name = m.group(1)!;
    final query = m.group(2) ?? '';
    _inlineTimer = Timer(const Duration(milliseconds: 400), () async {
      try {
        final bot = await widget.gateway.findBot(name);
        if (bot == null || !mounted || token != _inlineToken) return;
        final a = await widget.gateway.inlineQuery(
          widget.chat.id,
          bot.userId,
          query,
        );
        if (a == null || !mounted || token != _inlineToken) return;
        setState(() {
          _inlineQueryId = a.queryId;
          _inlineResults = a.results;
        });
      } on Object {
        // No inline results.
      }
    });
  }

  Future<void> _sendInline(InlineResult r) async {
    final id = _inlineQueryId;
    setState(() => _inlineResults = const []);
    _text.clear();
    try {
      await widget.gateway.sendInlineResult(widget.chat.id, id, r.id);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).botButtonFailed)),
        );
      }
    }
  }

  Widget _inlineBar() => Material(
    color: Theme.of(context).colorScheme.surfaceContainerHigh,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 220),
      child: ListView(
        key: const Key('inline-results'),
        shrinkWrap: true,
        children: [
          for (final r in _inlineResults)
            ListTile(
              key: Key('inline-${r.id}'),
              dense: true,
              title: Text(
                r.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: r.description.isEmpty
                  ? null
                  : Text(
                      r.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
              onTap: () => unawaited(_sendInline(r)),
            ),
        ],
      ),
    ),
  );

  void _updateMentions(String value) {
    if (widget.chat.kind != ChatKind.group) return;
    final cursor = _text.selection.isValid ? _text.selection.end : value.length;
    final before = value.substring(0, cursor.clamp(0, value.length));
    final m = _mentionAtEnd.firstMatch(before);
    final token = ++_mentionToken;
    if (m == null) {
      if (_mentions.isNotEmpty) setState(() => _mentions = const []);
      return;
    }
    unawaited(() async {
      try {
        final found = await widget.gateway.members(
          widget.chat.id,
          query: m.group(1) ?? '',
          limit: 8,
        );
        if (!mounted || token != _mentionToken) return;
        setState(
          () => _mentions = [
            for (final x in found)
              if (x.username != null) x,
          ],
        );
      } on Object {
        // No suggestions.
      }
    }());
  }

  void _pickMention(ChatMember member) {
    final value = _text.text;
    final cursor = _text.selection.isValid ? _text.selection.end : value.length;
    final before = value.substring(0, cursor);
    final m = _mentionAtEnd.firstMatch(before);
    if (m == null) return;
    final start = before.length - (m.group(1) ?? '').length - 1;
    final inserted = '@${member.username} ';
    final next = value.replaceRange(start, cursor, inserted);
    _text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + inserted.length),
    );
    setState(() => _mentions = const []);
  }

  Widget _mentionBar() => SizedBox(
    height: 48,
    child: ListView(
      key: const Key('mention-bar'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      children: [
        for (final x in _mentions)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ActionChip(
              key: Key('mention-${x.userId}'),
              avatar: ChatAvatar(
                gateway: widget.gateway,
                title: x.name,
                fileId: x.avatarFileId,
                radius: 12,
              ),
              label: Text('${x.name}  @${x.username}'),
              onPressed: () => _pickMention(x),
            ),
          ),
      ],
    ),
  );

  /// Tells the other side we are typing, at most every 4 seconds.
  void _typed(String value) {
    if (value.isEmpty || widget.chat.secret) return;
    if (AppScope.maybeOf(context)?.settings.ghostNoTyping == true) return;
    final now = DateTime.now();
    final last = _lastTyping;
    if (last != null && now.difference(last) < const Duration(seconds: 4)) {
      return;
    }
    _lastTyping = now;
    unawaited(widget.gateway.setTyping(widget.chat.id));
  }

  void _format(String marker) {
    final sel = _text.selection;
    final r = applyMarker(_text.text, sel.start, sel.end, marker);
    _text.value = TextEditingValue(
      text: r.text,
      selection: TextSelection(baseOffset: r.start, extentOffset: r.end),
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
          PopupMenuButton<String>(
            key: const Key('chat-format'),
            tooltip: l.chatFormat,
            icon: const Icon(Icons.text_format),
            onSelected: _format,
            itemBuilder: (_) => [
              PopupMenuItem(
                value: '**',
                child: Text(
                  l.formatBold,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              PopupMenuItem(
                value: '__',
                child: Text(
                  l.formatItalic,
                  style: const TextStyle(fontStyle: FontStyle.italic),
                ),
              ),
              PopupMenuItem(
                value: '^^',
                child: Text(
                  l.formatUnderline,
                  style: const TextStyle(decoration: TextDecoration.underline),
                ),
              ),
              PopupMenuItem(
                value: '~~',
                child: Text(
                  l.formatStrike,
                  style: const TextStyle(
                    decoration: TextDecoration.lineThrough,
                  ),
                ),
              ),
              PopupMenuItem(
                value: '`',
                child: Text(
                  l.formatMono,
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
              ),
              PopupMenuItem(value: '||', child: Text(l.formatSpoiler)),
            ],
          ),
          Expanded(
            child: Focus(
              // Windows: Enter sends, Shift+Enter makes a new line.
              onKeyEvent: (node, e) {
                if ((defaultTargetPlatform == TargetPlatform.windows ||
                        AppScope.maybeOf(
                              context,
                            )?.settings.flag('chat.sendEnter') ==
                            true) &&
                    e is KeyDownEvent &&
                    e.logicalKey == LogicalKeyboardKey.enter &&
                    !HardwareKeyboard.instance.isShiftPressed) {
                  _send();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: TextField(
                controller: _text,
                undoController: _undo,
                enableIMEPersonalizedLearning:
                    AppScope.maybeOf(
                      context,
                    )?.settings.flag('chat.privateKeyboard') !=
                    true,
                onChanged: (v) {
                  _typed(v);
                  _updateMentions(v);
                  _updateInline(v);
                },
                minLines: 1,
                maxLines: 5,
                textInputAction:
                    AppScope.maybeOf(
                          context,
                        )?.settings.flag('chat.sendEnter') ==
                        true
                    ? TextInputAction.send
                    : TextInputAction.newline,
                onSubmitted:
                    AppScope.maybeOf(
                          context,
                        )?.settings.flag('chat.sendEnter') ==
                        true
                    ? (_) => _send()
                    : null,
                decoration: InputDecoration(
                  hintText: l.chatMessageHint,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
          ),
          ValueListenableBuilder<UndoHistoryValue>(
            valueListenable: _undo,
            builder: (context, v, _) => v.canUndo || v.canRedo
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        key: const Key('composer-undo'),
                        tooltip: l.undo,
                        icon: const Icon(Icons.undo),
                        onPressed: v.canUndo ? _undo.undo : null,
                      ),
                      IconButton(
                        key: const Key('composer-redo'),
                        tooltip: l.redo,
                        icon: const Icon(Icons.redo),
                        onPressed: v.canRedo ? _undo.redo : null,
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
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

/// "online", "last seen ..." or "N members" under the chat name.
class _StatusLine extends StatefulWidget {
  const _StatusLine({required this.gateway, required this.chat});

  final ChatGateway gateway;
  final ChatSummary chat;

  @override
  State<_StatusLine> createState() => _StatusLineState();
}

class _StatusLineState extends State<_StatusLine> {
  ChatStatus? _status;
  ChatActionChanged? _action;
  StreamSubscription<ChatEvent>? _sub;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _sub = widget.gateway.events.listen((e) {
      if (e is ChatActionChanged && e.chatId == widget.chat.id && mounted) {
        setState(() => _action = e.kind == null ? null : e);
      }
    });
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  String _actionText(AppLocalizations l, ChatActionChanged a) {
    final what = switch (a.kind!) {
      ChatActionKind.typing => l.actionTyping,
      ChatActionKind.recordingVoice => l.actionRecordingVoice,
      ChatActionKind.recordingVideo => l.actionRecordingVideo,
      ChatActionKind.uploading => l.actionUploading,
      ChatActionKind.choosingSticker => l.actionChoosingSticker,
    };
    return a.who == null ? what : '${a.who} · $what';
  }

  Future<void> _load() async {
    try {
      final s = await widget.gateway.chatStatus(widget.chat);
      if (mounted) setState(() => _status = s);
    } on Object {
      // No status line.
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    final l = AppLocalizations.of(context);
    final act = _action;
    if (act != null) {
      return Text(
        _actionText(l, act),
        key: const Key('chat-action'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      );
    }
    if (s == null) return const SizedBox.shrink();
    final p = s.profile;
    final text = p != null
        ? presenceText(l, MaterialLocalizations.of(context), p)
        : (s.memberCount == null ? '' : l.groupMemberCount(s.memberCount!));
    if (text.isEmpty) return const SizedBox.shrink();
    final online = p?.presence == PresenceKind.online;
    return Text(
      text,
      key: const Key('chat-status'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: online ? Theme.of(context).colorScheme.primary : null,
      ),
    );
  }
}

/// Telegram's link card: site, title and a few lines of the page text.
class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.preview});

  final LinkPreview preview;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final uri = Uri.tryParse(preview.url);
    return InkWell(
      key: const Key('bubble-preview'),
      onTap: uri == null
          ? null
          : () => unawaited(const SystemLauncher().open(uri)),
      child: Container(
        margin: const EdgeInsets.only(top: 6, bottom: 2),
        padding: const EdgeInsets.only(left: 8),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: scheme.primary, width: 3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (preview.siteName.isNotEmpty)
              Text(
                preview.siteName,
                style: TextStyle(
                  color: scheme.primary,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
            if (preview.title.isNotEmpty)
              Text(
                preview.title,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            if (preview.description.isNotEmpty)
              Text(
                preview.description,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }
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
    this.moreKey,
  });

  final GlobalKey? moreKey;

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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          chatTitle(l, chat),
                          style: Theme.of(context).textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        _StatusLine(gateway: gateway, chat: chat),
                      ],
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
            KeyedSubtree(
              key: moreKey,
              child: IconButton(
                key: const Key('chat-more'),
                tooltip: l.chatMore,
                icon: const Icon(Icons.more_vert),
                onPressed: onMore,
              ),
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
    required this.onOpenMedia,
    required this.launcher,
    required this.onLink,
    this.onReact,
    this.onComments,
    this.onButton,
    this.translation,
    this.deleted = false,
  });

  /// Opens the comments of a channel post; `null` outside channels.
  final VoidCallback? onComments;
  final void Function(BotButton button)? onButton;
  final bool deleted;
  final String? translation;
  final ExternalLauncher launcher;
  final Future<bool> Function(Uri uri) onLink;

  final VoidCallback onOpenMedia;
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
    final bubbleFree = AppScope.maybeOf(context)?.settings.bubbleFree == true;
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
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(
                (AppScope.maybeOf(
                          context,
                        )?.settings.number('chat.corners', fallback: 12) ??
                        12)
                    .clamp(0, 24)
                    .toDouble(),
              ),
            ),
            elevation: bubbleFree ? 0 : null,
            color: bubbleFree
                ? Colors.transparent
                : mine
                ? scheme.primaryContainer
                : scheme.surfaceContainerHigh,
            clipBehavior: Clip.antiAlias,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(
                  MediaQuery.of(context).textScaler.scale(1) *
                      (AppScope.maybeOf(
                            context,
                          )?.settings.number('chat.textSize', fallback: 16) ??
                          16) /
                      16,
                ),
              ),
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
                    if (deleted)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          l.msgDeletedMark,
                          key: const Key('bubble-deleted'),
                          style: TextStyle(
                            color: scheme.error,
                            fontStyle: FontStyle.italic,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    if (m.forwardedFrom != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          m.forwardedFrom!.isEmpty
                              ? l.chatForwardedMark
                              : l.chatForwardedFrom(m.forwardedFrom!),
                          key: const Key('bubble-forwarded'),
                          style: TextStyle(
                            color: scheme.primary,
                            fontStyle: FontStyle.italic,
                            fontSize: 12,
                          ),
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
                        onTap: onOpenMedia,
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
                      if (m.entities.isEmpty)
                        SelectableText(m.text)
                      else
                        FormattedText(
                          text: m.text,
                          entities: m.entities,
                          launcher: launcher,
                          onLink: onLink,
                        ),
                    if (translation != null)
                      Container(
                        key: const Key('bubble-translation'),
                        margin: const EdgeInsets.only(top: 4),
                        padding: const EdgeInsets.only(left: 6),
                        decoration: BoxDecoration(
                          border: Border(
                            left: BorderSide(color: scheme.primary, width: 2),
                          ),
                        ),
                        child: SelectableText(
                          translation!,
                          style: const TextStyle(fontStyle: FontStyle.italic),
                        ),
                      ),
                    if (m.preview != null) _PreviewCard(preview: m.preview!),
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
                    if (m.buttons.isNotEmpty && onButton != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final row in m.buttons)
                              Row(
                                children: [
                                  for (final b in row)
                                    Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.all(2),
                                        child: OutlinedButton(
                                          key: Key('bot-btn-${m.id}-${b.text}'),
                                          style: OutlinedButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                            ),
                                          ),
                                          onPressed:
                                              b.kind == BotButtonKind.other
                                              ? null
                                              : () => onButton!(b),
                                          child: Text(
                                            b.text,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    if (m.commentCount > 0 && onComments != null)
                      InkWell(
                        key: Key('comments-${m.id}'),
                        onTap: onComments,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.chat_bubble_outline,
                                size: 16,
                                color: scheme.primary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                l.commentsCount(m.commentCount),
                                style: TextStyle(color: scheme.primary),
                              ),
                            ],
                          ),
                        ),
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
                        SendState.sent =>
                          m.edited
                              ? '${l.chatEdited} ${formatClock(m.date)}'
                              : formatClock(m.date),
                      }, style: Theme.of(context).textTheme.labelSmall),
                    ),
                  ],
                ),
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
