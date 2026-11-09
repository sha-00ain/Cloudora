import '../../domain/chat/chat_models.dart';

// Pure JSON -> model mapping for TDLib chat objects. No I/O here so it can be
// tested with sample payloads.

Map<String, dynamic>? _map(Object? v) => v is Map<String, dynamic>
    ? v
    : v is Map
    ? v.cast<String, dynamic>()
    : null;

int? _int(Object? v) => v is int ? v : (v is String ? int.tryParse(v) : null);

String _str(Object? v) => v is String ? v : '';

/// `order` and other int64 values arrive as JSON strings.
int _order(Object? v) => _int(v) ?? 0;

DateTime _date(Object? seconds) =>
    DateTime.fromMillisecondsSinceEpoch((_int(seconds) ?? 0) * 1000);

/// Kind and text of a message's content; also returns the attachment.
({MessageKind kind, String text, ChatAttachment? attachment}) mapContent(
  Object? contentJson,
) {
  final content = _map(contentJson);
  if (content == null) {
    return (kind: MessageKind.other, text: '', attachment: null);
  }
  String caption() => _str(_map(content['caption'])?['text']);
  switch (content['@type']) {
    case 'messageText':
      return (
        kind: MessageKind.text,
        text: _str(_map(content['text'])?['text']),
        attachment: null,
      );
    case 'messagePhoto':
      final photo = _map(content['photo']);
      final sizes =
          (photo?['sizes'] is List ? photo!['sizes'] as List : const [])
              .map(_map)
              .whereType<Map<String, dynamic>>()
              .toList();
      if (sizes.isEmpty) {
        return (kind: MessageKind.photo, text: caption(), attachment: null);
      }
      Map<String, dynamic> preview = sizes.last;
      for (final s in sizes) {
        if ((_int(s['width']) ?? 0) >= 320) {
          preview = s;
          break;
        }
      }
      final full = sizes.last;
      final fullFile = _map(full['photo']);
      final previewFile = _map(preview['photo']);
      final id = _int(fullFile?['id']);
      if (id == null) {
        return (kind: MessageKind.photo, text: caption(), attachment: null);
      }
      return (
        kind: MessageKind.photo,
        text: caption(),
        attachment: ChatAttachment(
          fileId: id,
          name: 'photo.jpg',
          size: _int(fullFile?['size']) ?? 0,
          mime: 'image/jpeg',
          previewFileId: _int(previewFile?['id']),
          width: _int(full['width']) ?? 0,
          height: _int(full['height']) ?? 0,
        ),
      );
    case 'messageVideo':
    case 'messageAnimation':
      final isVideo = content['@type'] == 'messageVideo';
      final v = _map(content[isVideo ? 'video' : 'animation']);
      final f = _map(v?[isVideo ? 'video' : 'animation']);
      final id = _int(f?['id']);
      if (v == null || id == null) {
        return (kind: MessageKind.video, text: caption(), attachment: null);
      }
      return (
        kind: MessageKind.video,
        text: caption(),
        attachment: ChatAttachment(
          fileId: id,
          name: _str(v['file_name']).isEmpty
              ? 'video.mp4'
              : _str(v['file_name']),
          size: _int(f?['size']) ?? 0,
          mime: _str(v['mime_type']),
          previewFileId: _int(_map(_map(v['thumbnail'])?['file'])?['id']),
          width: _int(v['width']) ?? 0,
          height: _int(v['height']) ?? 0,
          durationSeconds: _int(v['duration']) ?? 0,
        ),
      );
    case 'messageAudio':
      final a = _map(content['audio']);
      final f = _map(a?['audio']);
      final id = _int(f?['id']);
      if (a == null || id == null) {
        return (kind: MessageKind.audio, text: caption(), attachment: null);
      }
      final title = _str(a['title']);
      final name = _str(a['file_name']);
      return (
        kind: MessageKind.audio,
        text: caption(),
        attachment: ChatAttachment(
          fileId: id,
          name: name.isNotEmpty ? name : (title.isNotEmpty ? title : 'audio'),
          size: _int(f?['size']) ?? 0,
          mime: _str(a['mime_type']),
          durationSeconds: _int(a['duration']) ?? 0,
        ),
      );
    case 'messageVoiceNote':
      final a = _map(content['voice_note']);
      final f = _map(a?['voice']);
      final id = _int(f?['id']);
      if (a == null || id == null) {
        return (kind: MessageKind.voice, text: caption(), attachment: null);
      }
      return (
        kind: MessageKind.voice,
        text: caption(),
        attachment: ChatAttachment(
          fileId: id,
          name: 'voice.ogg',
          size: _int(f?['size']) ?? 0,
          mime: _str(a['mime_type']),
          durationSeconds: _int(a['duration']) ?? 0,
        ),
      );
    case 'messageDocument':
      final d = _map(content['document']);
      final f = _map(d?['document']);
      final id = _int(f?['id']);
      if (d == null || id == null) {
        return (kind: MessageKind.document, text: caption(), attachment: null);
      }
      return (
        kind: MessageKind.document,
        text: caption(),
        attachment: ChatAttachment(
          fileId: id,
          name: _str(d['file_name']).isEmpty ? 'file' : _str(d['file_name']),
          size: _int(f?['size']) ?? 0,
          mime: _str(d['mime_type']),
          previewFileId: _int(_map(_map(d['thumbnail'])?['file'])?['id']),
        ),
      );
    case 'messageSticker':
      final s = _map(content['sticker']);
      return (
        kind: MessageKind.sticker,
        text: _str(s?['emoji']),
        attachment: null,
      );
  }
  return (kind: MessageKind.other, text: '', attachment: null);
}

/// Position order and pin flag in the main chat list, or null when the chat is
/// not in it (archived, hidden).
({int order, bool pinned})? mainPosition(Object? positions) {
  if (positions is! List) return null;
  for (final p in positions) {
    final m = _map(p);
    final list = _map(m?['list']);
    if (m != null && list?['@type'] == 'chatListMain') {
      final order = _order(m['order']);
      if (order == 0) return null;
      return (order: order, pinned: m['is_pinned'] == true);
    }
  }
  return null;
}

/// Maps a TDLib `chat`. Returns null for chats that must not be listed:
/// secret chats and chats outside the main list.
ChatSummary? mapChat(
  Map<String, dynamic> chat, {
  required int? meId,
  bool requireMainList = true,
}) {
  final type = _map(chat['type']);
  final id = _int(chat['id']);
  if (type == null || id == null) return null;
  ChatKind kind;
  var canSend = true;
  switch (type['@type']) {
    case 'chatTypePrivate':
      kind = _int(type['user_id']) == meId
          ? ChatKind.savedMessages
          : ChatKind.person;
    case 'chatTypeBasicGroup':
      kind = ChatKind.group;
    case 'chatTypeSupergroup':
      if (type['is_channel'] == true) {
        kind = ChatKind.channel;
        canSend = false;
      } else {
        kind = ChatKind.group;
      }
    default:
      return null; // secret chats are not supported
  }
  final position = mainPosition(chat['positions']);
  if (position == null && requireMainList) return null;
  final last = _map(chat['last_message']);
  final content = last == null ? null : mapContent(last['content']);
  final mute = _int(_map(chat['notification_settings'])?['mute_for']) ?? 0;
  return ChatSummary(
    id: id,
    title: _str(chat['title']),
    kind: kind,
    lastKind: content?.kind,
    lastText: content?.text ?? '',
    lastDate: last == null ? null : _date(last['date']),
    unread: _int(chat['unread_count']) ?? 0,
    muted: mute > 0,
    pinned: position?.pinned ?? false,
    order: position?.order ?? 0,
    avatarFileId: _int(_map(_map(chat['photo'])?['small'])?['id']),
    canSend: canSend,
  );
}

/// Maps a TDLib `message`; [senderName] is resolved by the caller.
ChatMessage? mapMessage(Map<String, dynamic> m, {required String senderName}) {
  final id = _int(m['id']);
  final chatId = _int(m['chat_id']);
  if (id == null || chatId == null) return null;
  final content = mapContent(m['content']);
  final reply = _map(m['reply_to']);
  final sending = _map(m['sending_state'])?['@type'];
  return ChatMessage(
    id: id,
    chatId: chatId,
    senderName: senderName,
    outgoing: m['is_outgoing'] == true,
    date: _date(m['date']),
    kind: content.kind,
    text: content.text,
    attachment: content.attachment,
    replyToId: reply?['@type'] == 'messageReplyToMessage'
        ? _int(reply?['message_id'])
        : null,
    state: sending == 'messageSendingStateFailed'
        ? SendState.failed
        : sending == 'messageSendingStatePending'
        ? SendState.sending
        : SendState.sent,
  );
}

/// Id of the user/chat that sent [message] and whether it is a user.
({int id, bool isUser})? senderOf(Map<String, dynamic> message) {
  final s = _map(message['sender_id']);
  if (s == null) return null;
  if (s['@type'] == 'messageSenderUser') {
    final id = _int(s['user_id']);
    return id == null ? null : (id: id, isUser: true);
  }
  final id = _int(s['chat_id']);
  return id == null ? null : (id: id, isUser: false);
}

/// Parses `updateChatFolders.chat_folders`. The folder name is a
/// `chatFolderName` (formatted text) in current TDLib and a plain `title` in
/// older versions; both are accepted. Folders without a name are dropped.
List<ChatFolder> mapChatFolders(Object? raw) {
  if (raw is! List) return const [];
  final out = <ChatFolder>[];
  for (final f in raw) {
    final m = _map(f);
    final id = m == null ? null : _int(m['id']);
    if (m == null || id == null) continue;
    var title = '';
    final name = _map(m['name']);
    final text = name?['text'];
    if (text is Map && text['text'] is String) {
      title = text['text'] as String;
    } else if (text is String) {
      title = text;
    } else if (m['title'] is String) {
      title = m['title'] as String;
    }
    if (title.trim().isEmpty) continue;
    out.add(ChatFolder(id: id, title: title.trim()));
  }
  return out;
}

/// Maps a scheduled `message`. The send time comes from `scheduling_state`;
/// [fallback] is used when Telegram did not include one.
ScheduledMessage? mapScheduled(Map<String, dynamic> m, {DateTime? fallback}) {
  final id = _int(m['id']);
  final chatId = _int(m['chat_id']);
  if (id == null || chatId == null) return null;
  final state = _map(m['scheduling_state']);
  DateTime? at;
  if (state?['@type'] == 'messageSchedulingStateSendAtDate') {
    final secs = _int(state?['send_date']);
    if (secs != null) at = _date(secs);
  }
  at ??= fallback;
  if (at == null) return null; // "send when online" messages are not supported
  final content = mapContent(m['content']);
  return ScheduledMessage(
    id: id,
    chatId: chatId,
    kind: content.kind,
    text: content.text,
    sendAt: at,
  );
}
