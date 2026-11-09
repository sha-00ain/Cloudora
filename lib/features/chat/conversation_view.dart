import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../domain/chat/schedule_rules.dart';
import '../../l10n/app_localizations.dart';
import '../../app/app_scope.dart';
import '../files/file_picker_port.dart';
import 'chat_labels.dart';
import 'chat_media.dart';
import 'chat_search_page.dart';
import 'conversation_controller.dart';
import 'scheduled_page.dart';

/// One open chat: header, messages and the composer.
class ConversationView extends StatefulWidget {
  const ConversationView({
    required this.gateway,
    required this.chat,
    required this.picker,
    this.onBack,
    super.key,
  });

  final ChatGateway gateway;
  final ChatSummary chat;
  final FilePickerPort picker;
  final VoidCallback? onBack;

  @override
  State<ConversationView> createState() => _ConversationViewState();
}

class _ConversationViewState extends State<ConversationView> {
  late final ConversationController _c = ConversationController(
    widget.gateway,
    widget.chat,
  );
  final _text = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _c.addListener(_onChanged);
    _scroll.addListener(_onScroll);
    unawaited(_c.start());
  }

  @override
  void dispose() {
    _c.removeListener(_onChanged);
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
    final at = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    final ok = await _c.schedule(text, at);
    if (!ok || !mounted) return;
    _text.clear();
    messenger.showSnackBar(
      SnackBar(
        content: Text(l.chatScheduledOk(formatScheduleTime(context, at))),
      ),
    );
  }

  void _openScheduled() {
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ScheduledPage(controller: _c),
        ),
      ),
    );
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
    switch (action) {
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
        controller.dispose();
        if (edited != null) await _c.editText(m, edited);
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
              onScheduled: widget.chat.canSend ? _openScheduled : null,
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
            _Bubble(
              message: m,
              gateway: widget.gateway,
              showSender: group && !m.outgoing,
              replyTo: _c.byId(m.replyToId),
              onMenu: () => unawaited(_menu(m)),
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
          IconButton(
            key: const Key('chat-schedule'),
            tooltip: l.chatSchedule,
            icon: const Icon(Icons.schedule_send_outlined),
            onPressed: () => unawaited(_schedule()),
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
    child: Text(
      l.chatReadOnly,
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header({
    required this.chat,
    required this.gateway,
    this.onBack,
    this.onSearch,
    this.onScheduled,
  });

  final ChatSummary chat;
  final ChatGateway gateway;
  final VoidCallback? onBack;
  final VoidCallback? onSearch;
  final VoidCallback? onScheduled;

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
          ChatAvatar(
            gateway: gateway,
            title: chatTitle(l, chat),
            fileId: chat.avatarFileId,
            radius: 18,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              chatTitle(l, chat),
              style: Theme.of(context).textTheme.titleMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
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
  });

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
    final media = a != null &&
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
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      switch (m.state) {
                        SendState.sending => l.chatSending,
                        SendState.failed => l.chatSendFailed,
                        SendState.sent => formatClock(m.date),
                      },
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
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
