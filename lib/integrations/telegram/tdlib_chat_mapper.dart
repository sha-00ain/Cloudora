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
    case 'messagePoll':
      final poll = _map(content['poll']);
      final q = _str(_map(poll?['question'])?['text']).isNotEmpty
          ? _str(_map(poll?['question'])?['text'])
          : _str(poll?['question']);
      final options = <String>[];
      for (final o
          in poll?['options'] is List ? poll!['options'] as List : const []) {
        final om = _map(o);
        final t = _str(_map(om?['text'])?['text']).isNotEmpty
            ? _str(_map(om?['text'])?['text'])
            : _str(om?['text']);
        final pct = _int(om?['vote_percentage']);
        if (t.isNotEmpty) options.add(pct == null ? '• $t' : '• $t ($pct%)');
      }
      return (
        kind: MessageKind.text,
        text: ['📊 $q', ...options].join('\n'),
        attachment: null,
      );
    case 'messageLocation':
      final loc = _map(content['location']);
      final lat = loc?['latitude'];
      final lng = loc?['longitude'];
      return (
        kind: MessageKind.text,
        text:
            '📍 ${lat is num ? lat.toStringAsFixed(5) : ''}, ${lng is num ? lng.toStringAsFixed(5) : ''}',
        attachment: null,
      );
    case 'messageVenue':
      final v = _map(content['venue']);
      final loc = _map(v?['location']);
      final lat = loc?['latitude'];
      final lng = loc?['longitude'];
      return (
        kind: MessageKind.text,
        text:
            '📍 ${_str(v?['title'])}\n${_str(v?['address'])}\n${lat is num ? lat.toStringAsFixed(5) : ''}, ${lng is num ? lng.toStringAsFixed(5) : ''}',
        attachment: null,
      );
    case 'messageCall':
      final video = content['is_video'] == true;
      final secs = _int(content['duration']) ?? 0;
      final reason = _map(content['discard_reason'])?['@type'];
      final status = switch (reason) {
        'callDiscardReasonMissed' => 'missed',
        'callDiscardReasonDeclined' => 'declined',
        'callDiscardReasonDisconnected' => 'disconnected',
        _ => 'ended',
      };
      final mm = secs ~/ 60;
      final ss = (secs % 60).toString().padLeft(2, '0');
      return (
        kind: MessageKind.text,
        text:
            '${video ? '📹' : '📞'} ${video ? 'Video call' : 'Call'} ($status${secs > 0 ? ', $mm:$ss' : ''})',
        attachment: null,
      );
    case 'messageContact':
      final c = _map(content['contact']);
      final name = '${_str(c?['first_name'])} ${_str(c?['last_name'])}'.trim();
      return (
        kind: MessageKind.text,
        text: '👤 $name\n${_str(c?['phone_number'])}',
        attachment: null,
      );
    case 'messageSticker':
      final s = _map(content['sticker']);
      return (
        kind: MessageKind.sticker,
        text: _str(s?['emoji']),
        attachment: null,
      );
  }
  final service = _serviceText(content);
  if (service != null) {
    return (kind: MessageKind.text, text: service, attachment: null);
  }
  return (kind: MessageKind.other, text: '', attachment: null);
}

String _prize(Map<String, dynamic>? prize) {
  final stars = _int(prize?['star_count']) ?? 0;
  if (stars > 0) return '$stars ★';
  final months = _int(prize?['month_count']) ?? 0;
  return months > 0 ? 'Telegram Premium × $months mo' : '';
}

/// Text for gift, giveaway and similar service messages; null if unknown.
String? _serviceText(Map<String, dynamic> content) {
  switch (content['@type']) {
    case 'messageGiveaway':
      final p = _map(content['parameters']);
      final until = _int(p?['winners_selection_date']);
      final note = _str(p?['prize_description']);
      return [
        '🎁 Giveaway',
        '${_int(content['winner_count']) ?? 0} winners · ${_prize(_map(content['prize']))}',
        if (note.isNotEmpty) note,
        if (until != null && until > 0)
          'Winners are picked on ${DateTime.fromMillisecondsSinceEpoch(until * 1000).toLocal().toString().substring(0, 16)}',
      ].join('\n');
    case 'messageGiveawayCreated':
      return '🎁 A giveaway was created';
    case 'messageGiveawayCompleted':
      return '🎁 Giveaway completed · ${_int(content['winner_count']) ?? 0} winners';
    case 'messageGiveawayWinners':
      final n = _int(content['winner_count']) ?? 0;
      final ids = content['winner_user_ids'] is List
          ? (content['winner_user_ids'] as List).length
          : 0;
      return '🏆 Giveaway winners: $n${ids > 0 && ids < n ? ' (showing $ids)' : ''} · ${_prize(_map(content['prize']))}';
    case 'messageGiveawayPrizeStars':
      return '🎁 You won ${_int(content['star_count']) ?? 0} ★ in a giveaway';
    case 'messagePremiumGiftCode':
      return '🎁 Telegram Premium gift code · ${_int(content['month_count']) ?? 0} months';
    case 'messageGift':
      final g = _map(content['gift']);
      final text = _str(_map(content['text'])?['text']);
      return [
        '🎁 Gift · ${_int(g?['star_count']) ?? 0} ★',
        if (text.isNotEmpty) text,
      ].join('\n');
    case 'messageUpgradedGift':
      final g = _map(content['gift']);
      return '🎁 Unique gift: ${_str(g?['title'])} #${_int(g?['number']) ?? 0}';
    case 'messageGiftedStars':
      return '⭐ Gifted ${_int(content['star_count']) ?? 0} Stars';
  }
  return null;
}

/// Position order and pin flag in the main chat list, or null when the chat is
/// not in it (archived, hidden).
({int order, bool pinned})? mainPosition(
  Object? positions, {
  String listType = 'chatListMain',
}) {
  if (positions is! List) return null;
  for (final p in positions) {
    final m = _map(p);
    final list = _map(m?['list']);
    if (m != null && list?['@type'] == listType) {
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
  String listType = 'chatListMain',
}) {
  final type = _map(chat['type']);
  final id = _int(chat['id']);
  if (type == null || id == null) return null;
  ChatKind kind;
  var canSend = true;
  var secret = false;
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
    case 'chatTypeSecret':
      kind = ChatKind.person;
      secret = true;
    default:
      return null; // other chat types are not supported
  }
  final position = mainPosition(chat['positions'], listType: listType);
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
    draft: draftText(chat['draft_message']),
    autoDeleteSeconds: _int(chat['message_auto_delete_time']) ?? 0,
    markedUnread: chat['is_marked_as_unread'] == true,
    secret: secret,
    userId: (secret || kind == ChatKind.person) ? _int(type['user_id']) : null,
  );
}

/// Text of a TDLib `draftMessage`, or '' when there is none.
String draftText(Object? draft) {
  final input = _map(_map(draft)?['input_message_text']);
  return _str(_map(input?['text'])?['text']);
}

/// Reactions of a TDLib `messageInteractionInfo` (new and old TDLib shapes).
List<MessageReaction> mapReactions(Object? interactionInfo) {
  final raw = _map(interactionInfo)?['reactions'];
  final list = raw is List
      ? raw
      : (_map(raw)?['reactions'] is List
            ? _map(raw)!['reactions'] as List
            : const []);
  final out = <MessageReaction>[];
  for (final r in list) {
    final m = _map(r);
    if (m == null) continue;
    final type = _map(m['type']);
    final emoji = type?['@type'] == 'reactionTypeEmoji'
        ? _str(type?['emoji'])
        : _str(m['reaction']); // old TDLib: a plain emoji string
    final count = _int(m['total_count']) ?? 0;
    if (emoji.isEmpty || count <= 0) continue;
    out.add(
      MessageReaction(emoji: emoji, count: count, mine: m['is_chosen'] == true),
    );
  }
  return out;
}

/// Formatting and links of a message's text or caption.
List<TextEntity> mapEntities(Object? contentJson) {
  final content = _map(contentJson);
  final formatted = _map(content?['text']) ?? _map(content?['caption']);
  final raw = formatted?['entities'];
  if (raw is! List) return const [];
  final out = <TextEntity>[];
  for (final e in raw) {
    final m = _map(e);
    final type = _map(m?['type']);
    final offset = _int(m?['offset']);
    final length = _int(m?['length']);
    if (m == null ||
        type == null ||
        offset == null ||
        length == null ||
        length <= 0) {
      continue;
    }
    final kind = switch (type['@type']) {
      'textEntityTypeBold' => EntityKind.bold,
      'textEntityTypeItalic' => EntityKind.italic,
      'textEntityTypeUnderline' => EntityKind.underline,
      'textEntityTypeStrikethrough' => EntityKind.strike,
      'textEntityTypeCode' => EntityKind.code,
      'textEntityTypePre' || 'textEntityTypePreCode' => EntityKind.pre,
      'textEntityTypeSpoiler' => EntityKind.spoiler,
      'textEntityTypeUrl' => EntityKind.url,
      'textEntityTypeTextUrl' => EntityKind.textUrl,
      'textEntityTypeMention' => EntityKind.mention,
      'textEntityTypeHashtag' => EntityKind.hashtag,
      'textEntityTypeEmailAddress' => EntityKind.email,
      'textEntityTypePhoneNumber' => EntityKind.phone,
      'textEntityTypeBotCommand' => EntityKind.botCommand,
      _ => null,
    };
    if (kind == null) continue;
    out.add(
      TextEntity(
        kind: kind,
        offset: offset,
        length: length,
        url: kind == EntityKind.textUrl ? _str(type['url']) : null,
      ),
    );
  }
  return out;
}

/// Maps a TDLib `message`; [senderName] is resolved by the caller.
LinkPreview? mapLinkPreview(Object? contentJson) {
  final content = _map(contentJson);
  if (content == null || content['@type'] != 'messageText') return null;
  final p = _map(content['link_preview']) ?? _map(content['web_page']);
  if (p == null) return null;
  final url = _str(p['url']);
  if (url.isEmpty) return null;
  final d = p['description'];
  final description = d is Map ? _str(d['text']) : _str(d);
  final title = _str(p['title']);
  if (title.isEmpty && description.isEmpty) return null;
  return LinkPreview(
    url: url,
    siteName: _str(p['site_name']),
    title: title,
    description: description,
  );
}

ChatMessage? mapMessage(
  Map<String, dynamic> m, {
  required String senderName,
  String? forwardedFrom,
}) {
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
    reactions: mapReactions(m['interaction_info']),
    pinned: m['is_pinned'] == true,
    entities: mapEntities(m['content']),
    edited: (_int(m['edit_date']) ?? 0) > 0,
    forwardedFrom: forwardedFrom,
    preview: mapLinkPreview(m['content']),
    commentCount:
        _int(
          _map(_map(m['interaction_info'])?['reply_info'])?['reply_count'],
        ) ??
        0,
    buttons: mapBotButtons(m['reply_markup']),
    senderUserId: senderOf(m)?.isUser == true ? senderOf(m)?.id : null,
  );
}

/// Parses an inline keyboard (`replyMarkupInlineKeyboard`); other markups
/// (reply keyboards, force reply) give no buttons.
List<List<BotButton>> mapBotButtons(Object? markup) {
  final mk = _map(markup);
  if (mk == null || mk['@type'] != 'replyMarkupInlineKeyboard') return const [];
  final rows = mk['rows'];
  if (rows is! List) return const [];
  final out = <List<BotButton>>[];
  for (final row in rows) {
    if (row is! List) continue;
    final line = <BotButton>[];
    for (final b in row) {
      final bm = _map(b);
      if (bm == null) continue;
      final text = '${bm['text'] ?? ''}';
      final t = _map(bm['type']);
      final kind = t?['@type'];
      line.add(switch (kind) {
        'inlineKeyboardButtonTypeUrl' => BotButton(
          text: text,
          kind: BotButtonKind.url,
          data: '${t?['url'] ?? ''}',
        ),
        'inlineKeyboardButtonTypeLoginUrl' => BotButton(
          text: text,
          kind: BotButtonKind.url,
          data: '${t?['url'] ?? ''}',
        ),
        'inlineKeyboardButtonTypeCallback' => BotButton(
          text: text,
          kind: BotButtonKind.callback,
          data: '${t?['data'] ?? ''}',
        ),
        'inlineKeyboardButtonTypeWebApp' => BotButton(
          text: text,
          kind: BotButtonKind.webApp,
          data: '${t?['url'] ?? ''}',
        ),
        'inlineKeyboardButtonTypeSwitchInline' => BotButton(
          text: text,
          kind: BotButtonKind.switchInline,
          data: '${t?['query'] ?? ''}',
        ),
        'inlineKeyboardButtonTypeBuy' => BotButton(
          text: text,
          kind: BotButtonKind.buy,
        ),
        'inlineKeyboardButtonTypeCopyText' => BotButton(
          text: text,
          kind: BotButtonKind.copy,
          data: '${t?['text'] ?? ''}',
        ),
        _ => BotButton(text: text, kind: BotButtonKind.other),
      });
    }
    if (line.isNotEmpty) out.add(line);
  }
  return out;
}

/// Parses a reply keyboard (`replyMarkupShowKeyboard`); null for any other markup.
ReplyKeyboard? mapReplyKeyboard(Object? markup) {
  final mk = _map(markup);
  if (mk == null || mk['@type'] != 'replyMarkupShowKeyboard') return null;
  final rows = mk['rows'];
  if (rows is! List) return null;
  final out = <List<KeyboardButton>>[];
  for (final row in rows) {
    if (row is! List) continue;
    final line = <KeyboardButton>[];
    for (final b in row) {
      final bm = _map(b);
      if (bm == null) continue;
      final text = '${bm['text'] ?? ''}';
      final t = _map(bm['type']);
      line.add(switch (t?['@type']) {
        'keyboardButtonTypeText' => KeyboardButton(text: text),
        'keyboardButtonTypeRequestPhoneNumber' => KeyboardButton(
          text: text,
          kind: KeyboardButtonKind.phone,
        ),
        'keyboardButtonTypeRequestLocation' => KeyboardButton(
          text: text,
          kind: KeyboardButtonKind.location,
        ),
        'keyboardButtonTypeWebApp' => KeyboardButton(
          text: text,
          kind: KeyboardButtonKind.webApp,
          url: '${t?['url'] ?? ''}',
        ),
        _ => KeyboardButton(text: text, kind: KeyboardButtonKind.other),
      });
    }
    if (line.isNotEmpty) out.add(line);
  }
  if (out.isEmpty) return null;
  return ReplyKeyboard(
    rows: out,
    placeholder: '${mk['input_field_placeholder'] ?? ''}',
    oneTime: mk['one_time'] == true,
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
