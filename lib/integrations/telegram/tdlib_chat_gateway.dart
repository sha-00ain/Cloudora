import 'dart:async';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import 'td_transport.dart';
import 'tdlib_media_streamer.dart';
import '../../domain/preview/media_streamer.dart';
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

  void _patchChat(Object? id, void Function(Map<String, dynamic> chat) change) {
    final chat = id is int ? _chats[id] : null;
    if (chat == null) return;
    change(chat);
    unawaited(_emitChat(id as int));
  }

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
        case 'updateChatDraftMessage':
          _patchChat(u['chat_id'], (c) {
            c['draft_message'] = u['draft_message'];
            if (u['positions'] != null) c['positions'] = u['positions'];
          });
        case 'updateChatIsMarkedAsUnread':
          _patchChat(
            u['chat_id'],
            (c) => c['is_marked_as_unread'] = u['is_marked_as_unread'],
          );
        case 'updateChatMessageAutoDeleteTime':
          _patchChat(
            u['chat_id'],
            (c) =>
                c['message_auto_delete_time'] = u['message_auto_delete_time'],
          );
        case 'updateMessageInteractionInfo':
        case 'updateMessageIsPinned':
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
    MessageFilter filter = MessageFilter.all,
  }) async {
    if (query.trim().isEmpty && filter == MessageFilter.all) return const [];
    final r = await _request(<String, dynamic>{
      '@type': 'searchChatMessages',
      'chat_id': chatId,
      'query': query,
      'from_message_id': 0,
      'offset': 0,
      'limit': limit,
      'filter': <String, dynamic>{'@type': searchFilterType(filter)},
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

  /// TDLib `SearchMessagesFilter` class for a [MessageFilter].
  static String searchFilterType(MessageFilter f) => switch (f) {
    MessageFilter.all => 'searchMessagesFilterEmpty',
    MessageFilter.photos => 'searchMessagesFilterPhoto',
    MessageFilter.videos => 'searchMessagesFilterVideo',
    MessageFilter.files => 'searchMessagesFilterDocument',
    MessageFilter.audio => 'searchMessagesFilterAudio',
    MessageFilter.links => 'searchMessagesFilterUrl',
  };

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
  Future<void> forward(
    int fromChatId,
    List<int> messageIds,
    int toChatId,
  ) async {
    await _request(<String, dynamic>{
      '@type': 'forwardMessages',
      'chat_id': toChatId,
      'from_chat_id': fromChatId,
      'message_ids': messageIds,
      'send_copy': false,
      'remove_caption': false,
    });
  }

  @override
  Future<void> setMessagePinned(int chatId, int messageId, bool pinned) async {
    await _request(
      pinned
          ? <String, dynamic>{
              '@type': 'pinChatMessage',
              'chat_id': chatId,
              'message_id': messageId,
              'disable_notification': true,
              'only_for_self': false,
            }
          : <String, dynamic>{
              '@type': 'unpinChatMessage',
              'chat_id': chatId,
              'message_id': messageId,
            },
    );
  }

  @override
  Future<void> react(
    int chatId,
    int messageId,
    String emoji, {
    required bool add,
  }) async {
    final type = <String, dynamic>{
      '@type': 'reactionTypeEmoji',
      'emoji': emoji,
    };
    await _request(
      add
          ? <String, dynamic>{
              '@type': 'addMessageReaction',
              'chat_id': chatId,
              'message_id': messageId,
              'reaction_type': type,
              'is_big': false,
              'update_recent_reactions': true,
            }
          : <String, dynamic>{
              '@type': 'removeMessageReaction',
              'chat_id': chatId,
              'message_id': messageId,
              'reaction_type': type,
            },
    );
  }

  @override
  Future<void> setArchived(int chatId, bool archived) async {
    await _request(<String, dynamic>{
      '@type': 'addChatToList',
      'chat_id': chatId,
      'chat_list': <String, dynamic>{
        '@type': archived ? 'chatListArchive' : 'chatListMain',
      },
    });
  }

  @override
  Future<List<ChatSummary>> archivedChats() async {
    final me = await _meId();
    final storage = await _storageChatId();
    const list = <String, dynamic>{'@type': 'chatListArchive'};
    for (var i = 0; i < 20; i++) {
      try {
        await _request(<String, dynamic>{
          '@type': 'loadChats',
          'chat_list': list,
          'limit': 100,
        });
      } on TdError {
        break;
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
        final s = mapChat(chat, meId: me, listType: 'chatListArchive');
        if (s != null) result.add(s);
      }
    }
    result.sort((a, b) => b.order.compareTo(a.order));
    return result;
  }

  @override
  Future<void> markUnread(int chatId, bool unread) async {
    await _request(<String, dynamic>{
      '@type': 'toggleChatIsMarkedAsUnread',
      'chat_id': chatId,
      'is_marked_as_unread': unread,
    });
  }

  @override
  Future<void> clearHistory(int chatId, {bool forEveryone = false}) async {
    await _request(<String, dynamic>{
      '@type': 'deleteChatHistory',
      'chat_id': chatId,
      'remove_from_chat_list': false,
      'revoke': forEveryone,
    });
  }

  @override
  Future<void> setDraft(int chatId, String text) async {
    await _request(<String, dynamic>{
      '@type': 'setChatDraftMessage',
      'chat_id': chatId,
      'message_thread_id': 0,
      'draft_message': text.trim().isEmpty
          ? null
          : <String, dynamic>{
              '@type': 'draftMessage',
              'input_message_text': <String, dynamic>{
                '@type': 'inputMessageText',
                'text': <String, dynamic>{
                  '@type': 'formattedText',
                  'text': text,
                },
                'clear_draft': false,
              },
            },
    });
  }

  @override
  Future<void> setAutoDelete(int chatId, Duration? after) async {
    await _request(<String, dynamic>{
      '@type': 'setChatMessageAutoDeleteTime',
      'chat_id': chatId,
      'message_auto_delete_time': after?.inSeconds ?? 0,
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

  // ------------------------------------------------ Phases 26-31 additions

  Map<String, dynamic> _text(String t) => <String, dynamic>{
    '@type': 'formattedText',
    'text': t,
  };

  @override
  Future<String> translate(String text, String languageCode) async {
    final r = await _request(<String, dynamic>{
      '@type': 'translateText',
      'text': _text(text),
      'to_language_code': languageCode,
    });
    final out = r['text'];
    if (out is! String || out.isEmpty)
      throw const TdError(500, 'Empty translation');
    return out;
  }

  @override
  Future<int?> savedMessagesId() async {
    final me = await _meId();
    if (me == null) return null;
    final chat = await _request(<String, dynamic>{
      '@type': 'createPrivateChat',
      'user_id': me,
      'force': false,
    });
    final id = (chat['id'] as num?)?.toInt();
    if (id != null) _chats[id] = chat;
    return id;
  }

  static Map<String, dynamic> _scope(NotifyScope s) => <String, dynamic>{
    '@type': switch (s) {
      NotifyScope.privateChats => 'notificationSettingsScopePrivateChats',
      NotifyScope.groups => 'notificationSettingsScopeGroupChats',
      NotifyScope.channels => 'notificationSettingsScopeChannelChats',
    },
  };

  @override
  Future<bool> scopeMuted(NotifyScope scope) async {
    final r = await _request(<String, dynamic>{
      '@type': 'getScopeNotificationSettings',
      'scope': _scope(scope),
    });
    final mute = r['mute_for'];
    return mute is num && mute > 0;
  }

  @override
  Future<void> setScopeMuted(NotifyScope scope, bool muted) async {
    final r = await _request(<String, dynamic>{
      '@type': 'getScopeNotificationSettings',
      'scope': _scope(scope),
    });
    await _request(<String, dynamic>{
      '@type': 'setScopeNotificationSettings',
      'scope': _scope(scope),
      'notification_settings': <String, dynamic>{
        ...r,
        '@type': 'scopeNotificationSettings',
        'mute_for': muted ? muteForever.inSeconds : 0,
      },
    });
  }

  @override
  Future<ChatMessage> sendPoll(
    int chatId,
    String question,
    List<String> options, {
    bool anonymous = true,
    bool multiple = false,
  }) async {
    final m = await _request(<String, dynamic>{
      '@type': 'sendMessage',
      'chat_id': chatId,
      'input_message_content': <String, dynamic>{
        '@type': 'inputMessagePoll',
        'question': _text(question),
        'options': [
          for (final o in options)
            <String, dynamic>{'@type': 'inputPollOption', 'text': _text(o)},
        ],
        'is_anonymous': anonymous,
        'type': <String, dynamic>{
          '@type': 'pollTypeRegular',
          'allow_multiple_answers': multiple,
        },
        'open_period': 0,
        'close_date': 0,
        'is_closed': false,
      },
    });
    return _sent(m);
  }

  @override
  Future<ChatMessage> sendContact(
    int chatId, {
    required String phone,
    required String firstName,
    String lastName = '',
  }) async {
    final m = await _request(<String, dynamic>{
      '@type': 'sendMessage',
      'chat_id': chatId,
      'input_message_content': <String, dynamic>{
        '@type': 'inputMessageContact',
        'contact': <String, dynamic>{
          '@type': 'contact',
          'phone_number': phone,
          'first_name': firstName,
          'last_name': lastName,
          'vcard': '',
          'user_id': 0,
        },
      },
    });
    return _sent(m);
  }

  Future<Map<String, dynamic>> _chat(int chatId) async {
    final c = _chats[chatId];
    if (c != null) return c;
    final chat = await _request(<String, dynamic>{
      '@type': 'getChat',
      'chat_id': chatId,
    });
    return _chats[chatId] = chat;
  }

  static MyChatRights rightsOf(Object? status) {
    if (status is! Map) return const MyChatRights(isMember: false);
    final type = status['@type'];
    switch (type) {
      case 'chatMemberStatusCreator':
        return MyChatRights(
          isMember: status['is_member'] != false,
          isAdmin: true,
          canEditInfo: true,
          canRestrict: true,
          canInvite: true,
          canPromote: true,
        );
      case 'chatMemberStatusAdministrator':
        final r = status['rights'] is Map ? status['rights'] as Map : status;
        return MyChatRights(
          isAdmin: true,
          canEditInfo: r['can_change_info'] == true,
          canRestrict: r['can_restrict_members'] == true,
          canInvite: r['can_invite_users'] == true,
          canPromote: r['can_promote_members'] == true,
        );
      case 'chatMemberStatusMember':
        return const MyChatRights();
      case 'chatMemberStatusRestricted':
        return MyChatRights(isMember: status['is_member'] != false);
      default:
        return const MyChatRights(isMember: false);
    }
  }

  @override
  Future<ChatDetails> details(int chatId) async {
    final chat = await _chat(chatId);
    final type = chat['type'];
    final title = '${chat['title'] ?? ''}';
    if (type is Map && type['@type'] == 'chatTypeSupergroup') {
      final id = type['supergroup_id'];
      final g = await _request(<String, dynamic>{
        '@type': 'getSupergroup',
        'supergroup_id': id,
      });
      final full = await _request(<String, dynamic>{
        '@type': 'getSupergroupFullInfo',
        'supergroup_id': id,
      });
      return ChatDetails(
        title: title,
        description: '${full['description'] ?? ''}',
        memberCount:
            (full['member_count'] as num?)?.toInt() ??
            (g['member_count'] as num?)?.toInt() ??
            0,
        rights: rightsOf(g['status']),
        slowModeSeconds: (full['slow_mode_delay'] as num?)?.toInt() ?? 0,
      );
    }
    if (type is Map && type['@type'] == 'chatTypeBasicGroup') {
      final id = type['basic_group_id'];
      final g = await _request(<String, dynamic>{
        '@type': 'getBasicGroup',
        'basic_group_id': id,
      });
      final full = await _request(<String, dynamic>{
        '@type': 'getBasicGroupFullInfo',
        'basic_group_id': id,
      });
      final members = full['members'];
      return ChatDetails(
        title: title,
        description: '${full['description'] ?? ''}',
        memberCount:
            (g['member_count'] as num?)?.toInt() ??
            (members is List ? members.length : 0),
        rights: rightsOf(g['status']),
      );
    }
    throw const TdError(400, 'Not a group or channel');
  }

  late final TdlibMediaStreamer _streamer = TdlibMediaStreamer(_request);

  @override
  Future<MediaStream?> openStream(ChatAttachment a) async {
    try {
      return await _streamer.openFileId(a.fileId, size: a.size, mime: a.mime);
    } on Object {
      return null;
    }
  }

  @override
  Future<FileProgress> fileProgress(int fileId) async {
    final r = await _request(<String, dynamic>{
      '@type': 'getFile',
      'file_id': fileId,
    });
    final local = r['local'] is Map ? r['local'] as Map : const {};
    final total =
        (r['size'] as num?)?.toInt() ??
        (r['expected_size'] as num?)?.toInt() ??
        0;
    final done = local['is_downloading_completed'] == true;
    final path = local['path'] is String && (local['path'] as String).isNotEmpty
        ? local['path'] as String
        : null;
    final downloaded = done
        ? total
        : (local['downloaded_size'] as num?)?.toInt() ?? 0;
    return FileProgress(
      downloaded: downloaded,
      total: total,
      done: done,
      path: done ? path : null,
    );
  }

  @override
  Future<void> startDownload(int fileId) async {
    await _request(<String, dynamic>{
      '@type': 'downloadFile',
      'file_id': fileId,
      'priority': 16,
      'offset': 0,
      'limit': 0,
      'synchronous': false,
    });
  }

  @override
  Future<void> cancelDownload(int fileId) async {
    await _request(<String, dynamic>{
      '@type': 'cancelDownloadFile',
      'file_id': fileId,
      'only_if_pending': false,
    });
  }

  @override
  Future<ContactProfile> contactProfile(int chatId) async {
    final chat = await _chat(chatId);
    final type = chat['type'];
    final uid = type is Map ? (type['user_id'] as num?)?.toInt() : null;
    if (uid == null) throw const TdError(400, 'Not a private chat');
    final user = await _request(<String, dynamic>{
      '@type': 'getUser',
      'user_id': uid,
    });
    Map<String, dynamic> full = const {};
    try {
      full = await _request(<String, dynamic>{
        '@type': 'getUserFullInfo',
        'user_id': uid,
      });
    } on TdError {
      // The basic data is still worth showing.
    }
    final names = <String>[
      '${user['first_name'] ?? ''}'.trim(),
      '${user['last_name'] ?? ''}'.trim(),
    ].where((e) => e.isNotEmpty).join(' ');
    final usernames = user['usernames'];
    final active = usernames is Map && usernames['active_usernames'] is List
        ? (usernames['active_usernames'] as List).whereType<String>().toList()
        : const <String>[];
    final bioRaw = full['bio'];
    final bio = bioRaw is Map ? '${bioRaw['text'] ?? ''}' : '${bioRaw ?? ''}';
    final status = user['status'];
    final statusType = status is Map ? status['@type'] : null;
    final wasOnline = status is Map
        ? (status['was_online'] as num?)?.toInt()
        : null;
    final phone = '${user['phone_number'] ?? ''}';
    final ut = user['type'];
    return ContactProfile(
      userId: uid,
      name: names.isEmpty ? '${chat['title'] ?? ''}' : names,
      username: active.isEmpty ? null : active.first,
      phone: phone.isEmpty ? null : (phone.startsWith('+') ? phone : '+$phone'),
      bio: bio,
      presence: switch (statusType) {
        'userStatusOnline' => PresenceKind.online,
        'userStatusOffline' =>
          wasOnline != null && wasOnline > 0
              ? PresenceKind.lastSeen
              : PresenceKind.hidden,
        'userStatusRecently' => PresenceKind.recently,
        'userStatusLastWeek' => PresenceKind.lastWeek,
        'userStatusLastMonth' => PresenceKind.lastMonth,
        _ => PresenceKind.hidden,
      },
      lastSeen: wasOnline != null && wasOnline > 0
          ? DateTime.fromMillisecondsSinceEpoch(wasOnline * 1000)
          : null,
      isBot: ut is Map && ut['@type'] == 'userTypeBot',
      isContact: user['is_contact'] == true,
      blocked: full['block_list'] != null || full['is_blocked'] == true,
    );
  }

  @override
  Future<void> setBlocked(int userId, {required bool blocked}) async {
    await _request(<String, dynamic>{
      '@type': 'setMessageSenderBlockList',
      'sender_id': _user(userId),
      if (blocked) 'block_list': <String, dynamic>{'@type': 'blockListMain'},
    });
  }

  MemberRole _role(Object? status) =>
      switch (status is Map ? status['@type'] : null) {
        'chatMemberStatusCreator' => MemberRole.owner,
        'chatMemberStatusAdministrator' => MemberRole.admin,
        'chatMemberStatusRestricted' => MemberRole.restricted,
        _ => MemberRole.member,
      };

  @override
  Future<List<ChatMember>> members(
    int chatId, {
    String query = '',
    int limit = 200,
  }) async {
    final chat = await _chat(chatId);
    final type = chat['type'];
    List<dynamic> raw;
    if (type is Map && type['@type'] == 'chatTypeSupergroup') {
      final r = await _request(<String, dynamic>{
        '@type': 'getSupergroupMembers',
        'supergroup_id': type['supergroup_id'],
        'filter': query.isEmpty
            ? <String, dynamic>{'@type': 'supergroupMembersFilterRecent'}
            : <String, dynamic>{
                '@type': 'supergroupMembersFilterSearch',
                'query': query,
              },
        'offset': 0,
        'limit': limit,
      });
      raw = r['members'] is List ? r['members'] as List : const [];
    } else if (type is Map && type['@type'] == 'chatTypeBasicGroup') {
      final r = await _request(<String, dynamic>{
        '@type': 'getBasicGroupFullInfo',
        'basic_group_id': type['basic_group_id'],
      });
      raw = r['members'] is List ? r['members'] as List : const [];
    } else {
      return const [];
    }
    final out = <ChatMember>[];
    for (final m in raw) {
      if (m is! Map) continue;
      final sender = m['member_id'] is Map ? m['member_id'] as Map : null;
      final uid = sender?['user_id'] is num
          ? (sender!['user_id'] as num).toInt()
          : (m['user_id'] as num?)?.toInt();
      if (uid == null) continue;
      final name = await _userName(uid);
      if (query.isNotEmpty && !name.toLowerCase().contains(query.toLowerCase()))
        continue;
      out.add(ChatMember(userId: uid, name: name, role: _role(m['status'])));
      if (out.length >= limit) break;
    }
    return out;
  }

  @override
  Future<void> leave(int chatId) async {
    await _request(<String, dynamic>{'@type': 'leaveChat', 'chat_id': chatId});
  }

  @override
  Future<void> setTitle(int chatId, String title) async {
    await _request(<String, dynamic>{
      '@type': 'setChatTitle',
      'chat_id': chatId,
      'title': title,
    });
  }

  @override
  Future<void> setDescription(int chatId, String description) async {
    await _request(<String, dynamic>{
      '@type': 'setChatDescription',
      'chat_id': chatId,
      'description': description,
    });
  }

  Map<String, dynamic> _user(int userId) => <String, dynamic>{
    '@type': 'messageSenderUser',
    'user_id': userId,
  };

  @override
  Future<void> removeMember(int chatId, int userId, {bool ban = false}) async {
    await _request(<String, dynamic>{
      '@type': 'setChatMemberStatus',
      'chat_id': chatId,
      'member_id': _user(userId),
      'status': <String, dynamic>{
        '@type': 'chatMemberStatusBanned',
        'banned_until_date': 0,
      },
    });
    if (!ban) await unbanMember(chatId, userId);
  }

  @override
  Future<void> unbanMember(int chatId, int userId) async {
    await _request(<String, dynamic>{
      '@type': 'setChatMemberStatus',
      'chat_id': chatId,
      'member_id': _user(userId),
      'status': <String, dynamic>{'@type': 'chatMemberStatusLeft'},
    });
  }

  @override
  Future<void> setSlowMode(int chatId, int seconds) async {
    await _request(<String, dynamic>{
      '@type': 'setChatSlowModeDelay',
      'chat_id': chatId,
      'slow_mode_delay': seconds,
    });
  }

  @override
  Future<String> createInviteLink(int chatId) async {
    final r = await _request(<String, dynamic>{
      '@type': 'createChatInviteLink',
      'chat_id': chatId,
      'name': '',
      'expiration_date': 0,
      'member_limit': 0,
      'creates_join_request': false,
    });
    final link = r['invite_link'];
    if (link is! String || link.isEmpty) throw const TdError(500, 'No link');
    return link;
  }

  @override
  Future<ChatSummary?> createSecretChat(int userId) async {
    final chat = await _request(<String, dynamic>{
      '@type': 'createNewSecretChat',
      'user_id': userId,
    });
    final id = (chat['id'] as num?)?.toInt();
    if (id == null) return null;
    _chats[id] = chat;
    return mapChat(chat, meId: await _meId(), requireMainList: false);
  }

  @override
  Future<List<BotCommand>> botCommands(int chatId) async {
    final chat = await _chat(chatId);
    final type = chat['type'];
    if (type is! Map || type['@type'] != 'chatTypePrivate') return const [];
    final uid = (type['user_id'] as num?)?.toInt();
    if (uid == null) return const [];
    final user = await _request(<String, dynamic>{
      '@type': 'getUser',
      'user_id': uid,
    });
    final ut = user['type'];
    if (ut is! Map || ut['@type'] != 'userTypeBot') return const [];
    final full = await _request(<String, dynamic>{
      '@type': 'getUserFullInfo',
      'user_id': uid,
    });
    final info = full['bot_info'];
    final raw = info is Map && info['commands'] is List
        ? info['commands'] as List
        : const [];
    return [
      for (final c in raw)
        if (c is Map &&
            c['command'] is String &&
            (c['command'] as String).isNotEmpty)
          BotCommand(
            command: c['command'] as String,
            description: '${c['description'] ?? ''}',
          ),
    ];
  }

  @override
  Future<ReportStep> report(
    int chatId, {
    String optionId = '',
    List<int> messageIds = const [],
    String text = '',
  }) async {
    final r = await _request(<String, dynamic>{
      '@type': 'reportChat',
      'chat_id': chatId,
      'option_id': optionId,
      'message_ids': messageIds,
      'text': text,
    });
    switch (r['@type']) {
      case 'reportChatResultOk':
        return const ReportStep.done();
      case 'reportChatResultMessagesRequired':
        return const ReportStep.messagesRequired();
      case 'reportChatResultTextRequired':
        return ReportStep.textRequired(
          '${r['option_id'] ?? optionId}',
          optional: r['is_optional'] == true,
        );
      case 'reportChatResultOptionRequired':
        final raw = r['options'] is List ? r['options'] as List : const [];
        return ReportStep.options('${r['title'] ?? ''}', [
          for (final o in raw)
            if (o is Map && o['id'] is String)
              ReportOption(id: o['id'] as String, text: '${o['text'] ?? ''}'),
        ]);
      default:
        throw const TdError(500, 'Unknown report result');
    }
  }

  @override
  Future<void> setAdmin(int chatId, int userId, {required bool admin}) async {
    await _request(<String, dynamic>{
      '@type': 'setChatMemberStatus',
      'chat_id': chatId,
      'member_id': _user(userId),
      'status': admin
          ? <String, dynamic>{
              '@type': 'chatMemberStatusAdministrator',
              'custom_title': '',
              'can_be_edited': true,
              'rights': <String, dynamic>{
                '@type': 'chatAdministratorRights',
                'can_manage_chat': true,
                'can_change_info': true,
                'can_delete_messages': true,
                'can_invite_users': true,
                'can_restrict_members': true,
                'can_pin_messages': true,
                'can_promote_members': false,
                'is_anonymous': false,
              },
            }
          : <String, dynamic>{'@type': 'chatMemberStatusMember'},
    });
  }

  @override
  Future<ChatMessage> sendLocation(
    int chatId,
    double latitude,
    double longitude,
  ) async {
    final m = await _request(<String, dynamic>{
      '@type': 'sendMessage',
      'chat_id': chatId,
      'input_message_content': <String, dynamic>{
        '@type': 'inputMessageLocation',
        'location': <String, dynamic>{
          '@type': 'location',
          'latitude': latitude,
          'longitude': longitude,
          'horizontal_accuracy': 0,
        },
        'live_period': 0,
        'heading': 0,
        'proximity_alert_radius': 0,
      },
    });
    return _sent(m);
  }

  @override
  Future<ChatMessage> sendVoiceNote(
    int chatId,
    String path,
    int seconds,
  ) async {
    final m = await _request(<String, dynamic>{
      '@type': 'sendMessage',
      'chat_id': chatId,
      'input_message_content': <String, dynamic>{
        '@type': 'inputMessageVoiceNote',
        'voice_note': <String, dynamic>{
          '@type': 'inputFileLocal',
          'path': path,
        },
        'duration': seconds,
        'waveform': '',
        'caption': <String, dynamic>{'@type': 'formattedText', 'text': ''},
      },
    });
    return _sent(m);
  }

  // ------------------------------------------------------------- folders

  static Map<String, dynamic> _folderName(String title) => <String, dynamic>{
    '@type': 'chatFolderName',
    'text': <String, dynamic>{
      '@type': 'formattedText',
      'text': title,
      'entities': <Object>[],
    },
    'animate_custom_emoji': false,
  };

  /// Copies a folder as Telegram sent it, so fields this app does not know are kept.
  Future<Map<String, dynamic>> _folder(int id) async {
    final f = await _request(<String, dynamic>{
      '@type': 'getChatFolder',
      'chat_folder_id': id,
    });
    return Map<String, dynamic>.of(f);
  }

  Future<void> _edit(int id, Map<String, dynamic> folder) async {
    await _request(<String, dynamic>{
      '@type': 'editChatFolder',
      'chat_folder_id': id,
      'folder': folder,
    });
  }

  @override
  Future<void> createFolder(String title, List<int> chatIds) async {
    await _request(<String, dynamic>{
      '@type': 'createChatFolder',
      'folder': <String, dynamic>{
        '@type': 'chatFolder',
        'name': _folderName(title),
        'color_id': -1,
        'is_shareable': false,
        'pinned_chat_ids': <int>[],
        'included_chat_ids': chatIds,
        'excluded_chat_ids': <int>[],
        'exclude_muted': false,
        'exclude_read': false,
        'exclude_archived': false,
        'include_contacts': false,
        'include_non_contacts': false,
        'include_bots': false,
        'include_groups': false,
        'include_channels': false,
      },
    });
  }

  @override
  Future<void> renameFolder(int folderId, String title) async {
    final f = await _folder(folderId);
    f['name'] = _folderName(title);
    await _edit(folderId, f);
  }

  @override
  Future<void> deleteFolder(int folderId) async {
    await _request(<String, dynamic>{
      '@type': 'deleteChatFolder',
      'chat_folder_id': folderId,
      'leave_chat_ids': <int>[],
    });
  }

  @override
  Future<void> setChatInFolder(
    int folderId,
    int chatId, {
    required bool included,
  }) async {
    final f = await _folder(folderId);
    List<int> ids(Object? v) => [
      for (final x in v is List ? v : const [])
        if (x is num) x.toInt(),
    ];
    final inc = ids(f['included_chat_ids'])..remove(chatId);
    final pin = ids(f['pinned_chat_ids'])..remove(chatId);
    if (included) inc.add(chatId);
    f['included_chat_ids'] = inc;
    f['pinned_chat_ids'] = pin;
    f['excluded_chat_ids'] = ids(f['excluded_chat_ids'])..remove(chatId);
    await _edit(folderId, f);
  }

  // --------------------------------------------------------- permissions

  @override
  Future<MemberPermissions> memberPermissions(int chatId) async {
    final chat = await _request(<String, dynamic>{
      '@type': 'getChat',
      'chat_id': chatId,
    });
    _chats[chatId] = chat;
    return permissionsFrom(chat['permissions']);
  }

  static MemberPermissions permissionsFrom(Object? raw) {
    final p = raw is Map ? raw : const {};
    bool b(String k) => p[k] == true;
    return MemberPermissions(
      sendMessages: b('can_send_basic_messages'),
      sendMedia:
          b('can_send_photos') &&
          b('can_send_videos') &&
          b('can_send_documents') &&
          b('can_send_audios') &&
          b('can_send_voice_notes') &&
          b('can_send_video_notes'),
      sendPolls: b('can_send_polls'),
      addLinkPreviews: b('can_add_link_previews'),
      inviteUsers: b('can_invite_users'),
      pinMessages: b('can_pin_messages'),
      changeInfo: b('can_change_info'),
    );
  }

  @override
  Future<void> setMemberPermissions(int chatId, MemberPermissions p) async {
    final chat = await _request(<String, dynamic>{
      '@type': 'getChat',
      'chat_id': chatId,
    });
    final old = chat['permissions'] is Map
        ? Map<String, dynamic>.of(chat['permissions'] as Map<String, dynamic>)
        : <String, dynamic>{'@type': 'chatPermissions'};
    old
      ..['@type'] = 'chatPermissions'
      ..['can_send_basic_messages'] = p.sendMessages
      ..['can_send_other_messages'] = p.sendMessages
      ..['can_send_photos'] = p.sendMedia
      ..['can_send_videos'] = p.sendMedia
      ..['can_send_documents'] = p.sendMedia
      ..['can_send_audios'] = p.sendMedia
      ..['can_send_voice_notes'] = p.sendMedia
      ..['can_send_video_notes'] = p.sendMedia
      ..['can_send_polls'] = p.sendPolls
      ..['can_add_link_previews'] = p.addLinkPreviews
      ..['can_invite_users'] = p.inviteUsers
      ..['can_pin_messages'] = p.pinMessages
      ..['can_change_info'] = p.changeInfo;
    await _request(<String, dynamic>{
      '@type': 'setChatPermissions',
      'chat_id': chatId,
      'permissions': old,
    });
  }

  // ------------------------------------------------- data, contacts, live

  @override
  Future<void> setLowData(bool on) async {
    final presets = await _request(<String, dynamic>{
      '@type': 'getAutoDownloadSettingsPresets',
    });
    final settings = presets[on ? 'low' : 'medium'];
    if (settings is! Map) throw const TdError(500, 'No download presets');
    for (final type in const [
      'networkTypeMobile',
      'networkTypeMobileRoaming',
    ]) {
      await _request(<String, dynamic>{
        '@type': 'setAutoDownloadSettings',
        'settings': settings,
        'type': <String, dynamic>{'@type': type},
      });
    }
  }

  @override
  Future<void> clearImportedContacts() async {
    await _request(<String, dynamic>{'@type': 'clearImportedContacts'});
  }

  @override
  Future<ChatMessage> sendLiveLocation(
    int chatId,
    double lat,
    double lng,
    int seconds,
  ) async {
    final m = await _request(<String, dynamic>{
      '@type': 'sendMessage',
      'chat_id': chatId,
      'input_message_content': <String, dynamic>{
        '@type': 'inputMessageLocation',
        'location': <String, dynamic>{
          '@type': 'location',
          'latitude': lat,
          'longitude': lng,
          'horizontal_accuracy': 0,
        },
        'live_period': seconds,
        'heading': 0,
        'proximity_alert_radius': 0,
      },
    });
    return _sent(m);
  }

  @override
  Future<void> updateLiveLocation(
    int chatId,
    int messageId,
    double lat,
    double lng,
  ) async {
    await _request(<String, dynamic>{
      '@type': 'editMessageLiveLocation',
      'chat_id': chatId,
      'message_id': messageId,
      'location': <String, dynamic>{
        '@type': 'location',
        'latitude': lat,
        'longitude': lng,
        'horizontal_accuracy': 0,
      },
      'live_period': 0,
      'heading': 0,
      'proximity_alert_radius': 0,
    });
  }

  @override
  Future<void> stopLiveLocation(int chatId, int messageId) async {
    await _request(<String, dynamic>{
      '@type': 'editMessageLiveLocation',
      'chat_id': chatId,
      'message_id': messageId,
    });
  }

  // ------------------------------------------------ stickers, GIFs, timers

  @override
  Future<List<StickerSetInfo>> stickerSets() async {
    final r = await _request(<String, dynamic>{
      '@type': 'getInstalledStickerSets',
      'sticker_type': <String, dynamic>{'@type': 'stickerTypeRegular'},
    });
    final raw = r['sets'] is List ? r['sets'] as List : const [];
    return [
      for (final s in raw)
        if (s is Map && s['id'] != null)
          StickerSetInfo(
            id: int.tryParse('${s['id']}') ?? 0,
            title: '${s['title'] ?? ''}',
          ),
    ];
  }

  @override
  Future<List<StickerItem>> stickersOf(int setId) async {
    final r = await _request(<String, dynamic>{
      '@type': 'getStickerSet',
      'set_id': setId,
    });
    final raw = r['stickers'] is List ? r['stickers'] as List : const [];
    final out = <StickerItem>[];
    for (final s in raw) {
      if (s is! Map) continue;
      final format = s['format'] is Map ? (s['format'] as Map)['@type'] : null;
      if (format != 'stickerFormatWebp')
        continue; // animated formats need a player
      final file = s['sticker'] is Map ? s['sticker'] as Map : null;
      final id = (file?['id'] as num?)?.toInt();
      if (id == null) continue;
      out.add(
        StickerItem(
          fileId: id,
          emoji: '${s['emoji'] ?? ''}',
          width: (s['width'] as num?)?.toInt() ?? 0,
          height: (s['height'] as num?)?.toInt() ?? 0,
        ),
      );
    }
    return out;
  }

  @override
  Future<ChatMessage> sendSticker(int chatId, StickerItem sticker) async {
    final m = await _request(<String, dynamic>{
      '@type': 'sendMessage',
      'chat_id': chatId,
      'input_message_content': <String, dynamic>{
        '@type': 'inputMessageSticker',
        'sticker': <String, dynamic>{
          '@type': 'inputFileId',
          'id': sticker.fileId,
        },
        'width': sticker.width,
        'height': sticker.height,
        'emoji': sticker.emoji,
      },
    });
    return _sent(m);
  }

  @override
  Future<List<GifItem>> savedGifs() async {
    final r = await _request(<String, dynamic>{'@type': 'getSavedAnimations'});
    final raw = r['animations'] is List ? r['animations'] as List : const [];
    final out = <GifItem>[];
    for (final a in raw) {
      if (a is! Map) continue;
      final file = a['animation'] is Map ? a['animation'] as Map : null;
      final id = (file?['id'] as num?)?.toInt();
      if (id == null) continue;
      final thumb = a['thumbnail'] is Map ? a['thumbnail'] as Map : null;
      final tf = thumb?['file'] is Map ? thumb!['file'] as Map : null;
      out.add(
        GifItem(
          fileId: id,
          previewFileId: (tf?['id'] as num?)?.toInt(),
          durationSeconds: (a['duration'] as num?)?.toInt() ?? 0,
          width: (a['width'] as num?)?.toInt() ?? 0,
          height: (a['height'] as num?)?.toInt() ?? 0,
        ),
      );
    }
    return out;
  }

  @override
  Future<ChatMessage> sendGif(int chatId, GifItem gif) async {
    final m = await _request(<String, dynamic>{
      '@type': 'sendMessage',
      'chat_id': chatId,
      'input_message_content': <String, dynamic>{
        '@type': 'inputMessageAnimation',
        'animation': <String, dynamic>{
          '@type': 'inputFileId',
          'id': gif.fileId,
        },
        'added_sticker_file_ids': <int>[],
        'duration': gif.durationSeconds,
        'width': gif.width,
        'height': gif.height,
        'caption': <String, dynamic>{'@type': 'formattedText', 'text': ''},
      },
    });
    return _sent(m);
  }

  @override
  Future<ChatMessage> sendDisappearingPhoto(
    int chatId,
    String path,
    int seconds,
  ) async {
    final dot = path.lastIndexOf('.');
    final ext = dot < 0 ? '' : path.substring(dot + 1).toLowerCase();
    if (!_photoExtensions.contains(ext))
      throw const TdError(400, 'Not a photo');
    if (seconds < 0 || seconds > 60) throw const TdError(400, 'Bad timer');
    final m = await _request(<String, dynamic>{
      '@type': 'sendMessage',
      'chat_id': chatId,
      'input_message_content': <String, dynamic>{
        '@type': 'inputMessagePhoto',
        'photo': <String, dynamic>{'@type': 'inputFileLocal', 'path': path},
        'width': 0,
        'height': 0,
        'caption': <String, dynamic>{'@type': 'formattedText', 'text': ''},
        'self_destruct_type': seconds == 0
            ? <String, dynamic>{'@type': 'messageSelfDestructTypeImmediately'}
            : <String, dynamic>{
                '@type': 'messageSelfDestructTypeTimer',
                'self_destruct_time': seconds,
              },
      },
    });
    return _sent(m);
  }
}
