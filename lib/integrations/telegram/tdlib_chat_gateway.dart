import 'dart:async';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import 'td_transport.dart';
import 'tdlib_chat_mapper.dart';

/// [ChatGateway] over TDLib. Keeps a small cache of chat objects so update
/// events (which carry only the changed field) can be turned into complete
/// [ChatSummary] values.
class TdlibChatGateway implements ChatGateway {
  TdlibChatGateway({
    required TdLongRequest request,
    required Stream<Map<String, dynamic>> updates,
    required Future<int?> Function() storageChatId,
    Map<String, dynamic>? initialFolders,
    this.retryDelay = const Duration(milliseconds: 400),
  }) : _request = request,
       _storageChatId = storageChatId,
       _folders = mapChatFolders(initialFolders?['chat_folders']) {
    _sub = updates.listen((u) => unawaited(_onUpdate(u)));
  }

  final TdLongRequest _request;
  final Future<int?> Function() _storageChatId;
  final Duration retryDelay;
  final _events = StreamController<ChatEvent>.broadcast();
  final _chats = <int, Map<String, dynamic>>{};
  final _userNames = <int, String>{};
  StreamSubscription<Map<String, dynamic>>? _sub;
  int? _me;
  List<ChatFolder> _folders;

  @override
  List<ChatFolder> get folders => List.unmodifiable(_folders);

  @override
  Stream<ChatEvent> get events => _events.stream;

  Future<void> dispose() async {
    await _sub?.cancel();
    await _events.close();
  }

  // ------------------------------------------------------------- helpers

  Future<int?> _meId() async {
    if (_me != null) return _me;
    try {
      final u = await _request(<String, dynamic>{'@type': 'getMe'});
      _me = u['id'] is int ? u['id'] as int : null;
    } on Object {
      // keep null: "Saved Messages" is then shown as a normal chat
    }
    return _me;
  }

  Future<String> _userName(int id) async {
    final cached = _userNames[id];
    if (cached != null) return cached;
    try {
      final u = await _request(<String, dynamic>{
        '@type': 'getUser',
        'user_id': id,
      });
      final name = '${u['first_name'] ?? ''} ${u['last_name'] ?? ''}'.trim();
      return _userNames[id] = name;
    } on Object {
      return '';
    }
  }

  Future<String> _senderName(Map<String, dynamic> message) async {
    if (message['is_outgoing'] == true) return '';
    final s = senderOf(message);
    if (s == null) return '';
    if (s.isUser) return _userName(s.id);
    final chat = _chats[s.id];
    return chat == null ? '' : '${chat['title'] ?? ''}';
  }

  Future<ChatMessage?> _map(Map<String, dynamic> message) async =>
      mapMessage(message, senderName: await _senderName(message));

  Future<void> _emitChat(int id) async {
    final chat = _chats[id];
    if (chat == null || id == await _storageChatId()) return;
    final summary = mapChat(chat, meId: await _meId());
    if (summary != null && !_events.isClosed) _events.add(ChatChanged(summary));
  }

  // ------------------------------------------------------------- updates

  Future<void> _onUpdate(Map<String, dynamic> u) async {
    try {
      switch (u['@type']) {
        case 'updateNewChat':
          final chat = u['chat'];
          if (chat is Map && chat['id'] is int) {
            _chats[chat['id'] as int] = chat.cast<String, dynamic>();
            await _emitChat(chat['id'] as int);
          }
        case 'updateChatFolders':
          _folders = mapChatFolders(u['chat_folders']);
          if (!_events.isClosed) _events.add(ChatFoldersChanged(folders));
        case 'updateChatLastMessage':
          final id = u['chat_id'];
          final chat = id is int ? _chats[id] : null;
          if (chat != null) {
            chat['last_message'] = u['last_message'];
            if (u['positions'] != null) chat['positions'] = u['positions'];
            await _emitChat(id as int);
          }
        case 'updateChatPosition':
          final id = u['chat_id'];
          final chat = id is int ? _chats[id] : null;
          final pos = u['position'];
          if (chat != null && pos is Map) {
            final list = <dynamic>[
              ...(chat['positions'] is List
                  ? chat['positions'] as List
                  : const []),
            ];
            final type = (pos['list'] as Map?)?['@type'];
            list.removeWhere(
              (p) => p is Map && (p['list'] as Map?)?['@type'] == type,
            );
            list.add(pos);
            chat['positions'] = list;
            await _emitChat(id as int);
          }
        case 'updateChatReadInbox':
          final id = u['chat_id'];
          final chat = id is int ? _chats[id] : null;
          if (chat != null) {
            chat['unread_count'] = u['unread_count'];
            await _emitChat(id as int);
          }
        case 'updateChatTitle':
          final id = u['chat_id'];
          final chat = id is int ? _chats[id] : null;
          if (chat != null) {
            chat['title'] = u['title'];
            await _emitChat(id as int);
          }
        case 'updateChatPhoto':
          final id = u['chat_id'];
          final chat = id is int ? _chats[id] : null;
          if (chat != null) {
            chat['photo'] = u['photo'];
            await _emitChat(id as int);
          }
        case 'updateChatNotificationSettings':
          final id = u['chat_id'];
          final chat = id is int ? _chats[id] : null;
          if (chat != null) {
            chat['notification_settings'] = u['notification_settings'];
            await _emitChat(id as int);
          }
        case 'updateNewMessage':
          final m = u['message'];
          if (m is Map) {
            final msg = await _map(m.cast<String, dynamic>());
            if (msg != null && !_events.isClosed)
              _events.add(MessageAdded(msg));
          }
        case 'updateMessageContent':
          final chatId = u['chat_id'];
          final messageId = u['message_id'];
          if (chatId is int && messageId is int) {
            final m = await _request(<String, dynamic>{
              '@type': 'getMessage',
              'chat_id': chatId,
              'message_id': messageId,
            });
            final msg = await _map(m);
            if (msg != null && !_events.isClosed)
              _events.add(MessageChanged(msg));
          }
        case 'updateMessageSendSucceeded':
        case 'updateMessageSendFailed':
          final m = u['message'];
          final old = u['old_message_id'];
          if (m is Map && old is int) {
            final msg = await _map(m.cast<String, dynamic>());
            if (msg != null && !_events.isClosed) {
              final failed = u['@type'] == 'updateMessageSendFailed';
              _events.add(
                MessageSettled(
                  old,
                  failed ? msg.copyWith(state: SendState.failed) : msg,
                ),
              );
            }
          }
        case 'updateDeleteMessages':
          final chatId = u['chat_id'];
          final ids = u['message_ids'];
          if (chatId is int &&
              ids is List &&
              u['is_permanent'] == true &&
              !_events.isClosed) {
            _events.add(MessagesDeleted(chatId, ids.whereType<int>().toList()));
          }
      }
    } on Object {
      // One bad update must never stop the stream.
    }
  }

  // ------------------------------------------------------------- requests

  @override
  Future<List<ChatSummary>> loadFolderChats(int folderId) async {
    final me = await _meId();
    final storage = await _storageChatId();
    final list = <String, dynamic>{
      '@type': 'chatListFolder',
      'chat_folder_id': folderId,
    };
    for (var i = 0; i < 20; i++) {
      try {
        await _request(<String, dynamic>{
          '@type': 'loadChats',
          'chat_list': list,
          'limit': 100,
        });
      } on TdError {
        break; // 404: all loaded
      }
    }
    final r = await _request(<String, dynamic>{
      '@type': 'getChats',
      'chat_list': list,
      'limit': 500,
    });
    final ids = r['chat_ids'];
    final result = <ChatSummary>[];
    if (ids is List) {
      for (final id in ids.whereType<int>()) {
        if (id == storage) continue;
        var chat = _chats[id];
        if (chat == null) {
          try {
            chat = await _request(<String, dynamic>{
              '@type': 'getChat',
              'chat_id': id,
            });
            _chats[id] = chat;
          } on TdError {
            continue;
          }
        }
        final s = mapChat(chat, meId: me, requireMainList: false);
        if (s != null) result.add(s);
      }
    }
    return result; // Telegram's own order for the folder
  }

  @override
  Future<List<ChatSummary>> loadChats() async {
    final me = await _meId();
    final storage = await _storageChatId();
    for (var i = 0; i < 20; i++) {
      try {
        await _request(<String, dynamic>{
          '@type': 'loadChats',
          'chat_list': <String, dynamic>{'@type': 'chatListMain'},
          'limit': 100,
        });
      } on TdError {
        break; // 404: all loaded
      }
    }
    final r = await _request(<String, dynamic>{
      '@type': 'getChats',
      'chat_list': <String, dynamic>{'@type': 'chatListMain'},
      'limit': 500,
    });
    final ids = r['chat_ids'];
    final result = <ChatSummary>[];
    if (ids is List) {
      for (final id in ids.whereType<int>()) {
        if (id == storage) continue;
        var chat = _chats[id];
        if (chat == null) {
          try {
            chat = await _request(<String, dynamic>{
              '@type': 'getChat',
              'chat_id': id,
            });
            _chats[id] = chat;
          } on TdError {
            continue;
          }
        }
        final s = mapChat(chat, meId: me);
        if (s != null) result.add(s);
      }
    }
    result.sort((a, b) => b.order.compareTo(a.order));
    return result;
  }

  static int? _smallPhotoId(Map<String, dynamic> user) {
    final photo = user['profile_photo'];
    if (photo is! Map) return null;
    final small = photo['small'];
    if (small is! Map) return null;
    final id = small['id'];
    return id is num ? id.toInt() : null;
  }

  @override
  Future<List<ContactSummary>> contacts() async {
    final r = await _request(<String, dynamic>{'@type': 'getContacts'});
    final raw = r['user_ids'];
    final ids = <int>[
      if (raw is List)
        for (final v in raw)
          if (v is num) v.toInt(),
    ];
    final out = <ContactSummary>[];
    for (var i = 0; i < ids.length; i += 20) {
      final batch = ids.skip(i).take(20);
      final users = await Future.wait(
        batch.map((id) async {
          try {
            return await _request(<String, dynamic>{
              '@type': 'getUser',
              'user_id': id,
            });
          } on Object {
            return null;
          }
        }),
      );
      for (final u in users) {
        if (u == null) continue;
        final userId = (u['id'] as num?)?.toInt();
        if (userId == null) continue;
        final name = '${u['first_name'] ?? ''} ${u['last_name'] ?? ''}'.trim();
        final names = (u['usernames'] as Map?)?['active_usernames'];
        final phone = u['phone_number'];
        out.add(
          ContactSummary(
            userId: userId,
            name: name.isEmpty ? '$userId' : name,
            username: names is List && names.isNotEmpty
                ? names.first as String
                : null,
            phone: phone is String && phone.isNotEmpty ? '+$phone' : null,
            avatarFileId: _smallPhotoId(u),
          ),
        );
      }
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  @override
  Future<ChatSummary?> openPrivateChat(int userId) async {
    final chat = await _request(<String, dynamic>{
      '@type': 'createPrivateChat',
      'user_id': userId,
      'force': false,
    });
    final id = (chat['id'] as num?)?.toInt();
    if (id == null) return null;
    _chats[id] = chat;
    return mapChat(chat, meId: await _meId(), requireMainList: false);
  }

  @override
  Future<void> open(int chatId) async {
    try {
      await _request(<String, dynamic>{'@type': 'openChat', 'chat_id': chatId});
    } on TdError {
      // live updates are a nicety; the history call still works
    }
  }

  @override
  Future<void> close(int chatId) async {
    try {
      await _request(<String, dynamic>{
        '@type': 'closeChat',
        'chat_id': chatId,
      });
    } on TdError {
      // ignore
    }
  }

  @override
  Future<List<ChatMessage>> history(
    int chatId, {
    int beforeMessageId = 0,
    int limit = 40,
  }) async {
    var best = <Map<String, dynamic>>[];
    for (var attempt = 0; attempt < 4; attempt++) {
      final r = await _request(<String, dynamic>{
        '@type': 'getChatHistory',
        'chat_id': chatId,
        'from_message_id': beforeMessageId,
        'offset': 0,
        'limit': limit,
        'only_local': false,
      });
      final list = r['messages'];
      final got = <Map<String, dynamic>>[
        if (list is List)
          for (final m in list)
            if (m is Map && m['id'] != beforeMessageId)
              m.cast<String, dynamic>(),
      ];
      if (got.length > best.length) best = got;
      // TDLib may answer from its local cache first; ask again for more.
      if (best.length >= limit) break;
      await Future<void>.delayed(retryDelay);
    }
    final out = <ChatMessage>[];
    for (final m in best) {
      final msg = await _map(m);
      if (msg != null) out.add(msg);
    }
    return out;
  }

  Future<ChatMessage> _sent(Map<String, dynamic> m) async {
    final msg = await _map(m);
    if (msg == null) throw const TdError(500, 'Unexpected response');
    return msg;
  }

  Map<String, dynamic>? _reply(int? id) => id == null
      ? null
      : <String, dynamic>{
          '@type': 'inputMessageReplyToMessage',
          'message_id': id,
        };

  @override
  Future<ChatMessage> sendText(int chatId, String text, {int? replyTo}) async {
    final m = await _request(<String, dynamic>{
      '@type': 'sendMessage',
      'chat_id': chatId,
      if (replyTo != null) 'reply_to': _reply(replyTo),
      'input_message_content': <String, dynamic>{
        '@type': 'inputMessageText',
        'text': <String, dynamic>{'@type': 'formattedText', 'text': text},
      },
    });
    return _sent(m);
  }

  static const _photoExtensions = {'jpg', 'jpeg', 'png', 'webp'};

  @override
  Future<ChatMessage> sendFile(
    int chatId,
    String path, {
    String caption = '',
    int? replyTo,
  }) async {
    final dot = path.lastIndexOf('.');
    final ext = dot < 0 ? '' : path.substring(dot + 1).toLowerCase();
    final isPhoto = _photoExtensions.contains(ext);
    final file = <String, dynamic>{'@type': 'inputFileLocal', 'path': path};
    final text = <String, dynamic>{'@type': 'formattedText', 'text': caption};
    final m = await _request(<String, dynamic>{
      '@type': 'sendMessage',
      'chat_id': chatId,
      if (replyTo != null) 'reply_to': _reply(replyTo),
      'input_message_content': isPhoto
          ? <String, dynamic>{
              '@type': 'inputMessagePhoto',
              'photo': file,
              'width': 0,
              'height': 0,
              'caption': text,
            }
          : <String, dynamic>{
              '@type': 'inputMessageDocument',
              'document': file,
              'caption': text,
            },
    });
    return _sent(m);
  }

  @override
  Future<ChatMessage> editText(int chatId, int messageId, String text) async {
    final m = await _request(<String, dynamic>{
      '@type': 'editMessageText',
      'chat_id': chatId,
      'message_id': messageId,
      'input_message_content': <String, dynamic>{
        '@type': 'inputMessageText',
        'text': <String, dynamic>{'@type': 'formattedText', 'text': text},
      },
    });
    return _sent(m);
  }

  @override
  Future<List<ChatMessage>> search(
    int chatId,
    String query, {
    int limit = 50,
  }) async {
    if (query.trim().isEmpty) return const [];
    final r = await _request(<String, dynamic>{
      '@type': 'searchChatMessages',
      'chat_id': chatId,
      'query': query,
      'from_message_id': 0,
      'offset': 0,
      'limit': limit,
      'filter': <String, dynamic>{'@type': 'searchMessagesFilterEmpty'},
    });
    final list = r['messages'];
    final out = <ChatMessage>[];
    if (list is List) {
      for (final m in list) {
        if (m is! Map) continue;
        final msg = await _map(m.cast<String, dynamic>());
        if (msg != null) out.add(msg);
      }
    }
    return out;
  }

  @override
  Future<void> markRead(int chatId, List<int> messageIds) async {
    if (messageIds.isEmpty) return;
    try {
      await _request(<String, dynamic>{
        '@type': 'viewMessages',
        'chat_id': chatId,
        'message_ids': messageIds,
        'source': <String, dynamic>{'@type': 'messageSourceChatHistory'},
        'force_read': true,
      });
    } on TdError {
      // reading state is best effort
    }
  }

  @override
  Future<void> deleteOwn(int chatId, List<int> messageIds) async {
    await _request(<String, dynamic>{
      '@type': 'deleteMessages',
      'chat_id': chatId,
      'message_ids': messageIds,
      'revoke': true,
    });
  }

  @override
  Future<void> setMuted(int chatId, Duration? muteFor) async {
    // setChatNotificationSettings replaces the whole object, so start from
    // the chat's current settings and change only the mute time.
    final chat = await _request(<String, dynamic>{
      '@type': 'getChat',
      'chat_id': chatId,
    });
    final current = chat['notification_settings'];
    final settings = <String, dynamic>{
      if (current is Map) ...current.cast<String, dynamic>(),
      '@type': 'chatNotificationSettings',
      'use_default_mute_for': false,
      'mute_for': muteFor == null ? 0 : muteFor.inSeconds,
    };
    await _request(<String, dynamic>{
      '@type': 'setChatNotificationSettings',
      'chat_id': chatId,
      'notification_settings': settings,
    });
  }

  @override
  Future<void> setPinned(int chatId, bool pinned) async {
    await _request(<String, dynamic>{
      '@type': 'toggleChatIsPinned',
      'chat_list': <String, dynamic>{'@type': 'chatListMain'},
      'chat_id': chatId,
      'is_pinned': pinned,
    });
  }

  @override
  Future<ScheduledMessage> scheduleText(
    int chatId,
    String text,
    DateTime sendAt, {
    int? replyTo,
  }) async {
    final secs = sendAt.millisecondsSinceEpoch ~/ 1000;
    final m = await _request(<String, dynamic>{
      '@type': 'sendMessage',
      'chat_id': chatId,
      if (replyTo != null) 'reply_to': _reply(replyTo),
      'options': <String, dynamic>{
        '@type': 'messageSendOptions',
        'scheduling_state': <String, dynamic>{
          '@type': 'messageSchedulingStateSendAtDate',
          'send_date': secs,
        },
      },
      'input_message_content': <String, dynamic>{
        '@type': 'inputMessageText',
        'text': <String, dynamic>{'@type': 'formattedText', 'text': text},
      },
    });
    final out = mapScheduled(m, fallback: sendAt);
    if (out == null) throw const TdError(500, 'Unexpected response');
    return out;
  }

  @override
  Future<List<ScheduledMessage>> scheduled(int chatId) async {
    final r = await _request(<String, dynamic>{
      '@type': 'getChatScheduledMessages',
      'chat_id': chatId,
    });
    final out = <ScheduledMessage>[];
    final list = r['messages'];
    if (list is List) {
      for (final m in list) {
        if (m is! Map) continue;
        final s = mapScheduled(m.cast<String, dynamic>());
        if (s != null) out.add(s);
      }
    }
    out.sort((a, b) => a.sendAt.compareTo(b.sendAt));
    return out;
  }

  @override
  Future<void> deleteScheduled(int chatId, List<int> messageIds) async {
    await _request(<String, dynamic>{
      '@type': 'deleteMessages',
      'chat_id': chatId,
      'message_ids': messageIds,
      'revoke': true,
    });
  }

  @override
  Future<String?> localPath(int fileId, {bool wait = true}) async {
    try {
      final r = await _request(<String, dynamic>{
        '@type': wait ? 'downloadFile' : 'getFile',
        'file_id': fileId,
        if (wait) ...<String, dynamic>{
          'priority': 16,
          'offset': 0,
          'limit': 0,
          'synchronous': true,
        },
      }, timeout: const Duration(minutes: 10));
      final local = r['local'];
      final done = local is Map && local['is_downloading_completed'] == true;
      final path = local is Map && local['path'] is String
          ? local['path'] as String
          : '';
      if (done && path.isNotEmpty) return path;
      if (!wait) {
        // Start fetching in the background; the caller can ask again later.
        unawaited(
          _request(<String, dynamic>{
            '@type': 'downloadFile',
            'file_id': fileId,
            'priority': 8,
            'offset': 0,
            'limit': 0,
            'synchronous': false,
          }).then<void>((_) {}, onError: (Object _) {}),
        );
      }
      return null;
    } on Object {
      return null;
    }
  }
}
