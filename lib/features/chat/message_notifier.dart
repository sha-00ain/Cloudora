import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../data/io/system_notifier.dart';
import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';

/// Shows a system notification for a new incoming message while the app is not
/// in front. Works while the process is alive (the app was just backgrounded,
/// or "Stay connected" keeps it running). It cannot wake a process that the
/// system has stopped; that would need push services (see docs/NOTIFICATIONS.md).
class MessageNotifier with WidgetsBindingObserver {
  MessageNotifier({
    required this.gateway,
    required this.notifier,
    required this.enabled,
    required this.showPreview,
    required this.restriction,
    this.clock = DateTime.now,
  });

  final ChatGateway gateway;
  final SystemNotifier notifier;
  final bool Function() enabled;
  final bool Function() showPreview;

  /// Parental control: when not null only these chats may notify.
  final Set<int>? Function() restriction;
  final DateTime Function() clock;

  final _chats = <int, ChatSummary>{};
  final _shown = <int>{};
  StreamSubscription<ChatEvent>? _sub;
  var _inFront = true;
  var _permissionAsked = false;

  void start() {
    final state = WidgetsBinding.instance.lifecycleState;
    _inFront = state == null || state == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    _sub = gateway.events.listen(onEvent, onError: (Object _) {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _inFront = state == AppLifecycleState.resumed;
    if (_inFront) {
      for (final id in _shown) {
        unawaited(notifier.cancel(id));
      }
      _shown.clear();
    } else if (!_permissionAsked && enabled()) {
      _permissionAsked = true;
      unawaited(notifier.requestPermission());
    }
  }

  static int notificationId(int chatId) => chatId & 0x7fffffff;

  static String describe(ChatMessage m) {
    final t = m.text.trim();
    final label = switch (m.kind) {
      MessageKind.text => '',
      MessageKind.photo => '📷',
      MessageKind.video => '🎬',
      MessageKind.audio => '🎵',
      MessageKind.voice => '🎤',
      MessageKind.document => '📎',
      MessageKind.sticker => '😀',
      MessageKind.other => '📎',
    };
    if (label.isEmpty) return t;
    return t.isEmpty ? label : '$label $t';
  }

  /// Public so it can be driven directly in tests.
  void onEvent(ChatEvent e) {
    if (e is ChatChanged) {
      _chats[e.chat.id] = e.chat;
      return;
    }
    if (e is! MessageAdded || _inFront || !enabled()) return;
    final m = e.message;
    if (m.outgoing) return;
    final chat = _chats[m.chatId];
    if (chat == null || chat.muted) return;
    final only = restriction();
    if (only != null && !only.contains(m.chatId)) return;
    // Old messages arriving while history loads are not news.
    if (clock().difference(m.date).abs() > const Duration(minutes: 2)) return;
    final id = notificationId(m.chatId);
    _shown.add(id);
    final preview = showPreview();
    final body = preview ? describe(m) : '';
    final title = chat.kind == ChatKind.person || m.senderName.isEmpty
        ? chat.title
        : '${chat.title}: ${m.senderName}';
    unawaited(notifier.show(id: id, title: title, body: body));
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_sub?.cancel());
  }
}
