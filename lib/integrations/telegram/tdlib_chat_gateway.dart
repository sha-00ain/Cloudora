import 'dart:async';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../domain/chat/telegram_link.dart';
import '../../domain/chat/text_format.dart';
import 'td_transport.dart';
import 'tdlib_media_streamer.dart';
import '../../domain/preview/media_streamer.dart';
import '../../domain/preview/share_source.dart';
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
  final _activeStories = <int, Map<String, dynamic>>{};
  StreamSubscription<Map<String, dynamic>>? _sub;
  int? _me;
  List<ChatFolder> _folders;

  @override
  List<ChatFolder> get folders => List.unmodifiable(_folders);

  @override
  Stream<ChatEvent> get events => _events.stream;

  @override
  Future<void> addContact(int userId, String firstName, String lastName) async {
    await _request(<String, dynamic>{
      '@type': 'addContact',
      'contact': <String, dynamic>{
        '@type': 'contact',
        'phone_number': '',
        'first_name': firstName,
        'last_name': lastName,
        'vcard': '',
        'user_id': userId,
      },
      'share_phone_number': false,
    });
  }

  @override
  Future<void> removeContact(int userId) async {
    await _request(<String, dynamic>{
      '@type': 'removeContacts',
      'user_ids': <int>[userId],
    });
  }

  @override
  Future<ChatMessage> shareContact(int toChatId, int userId) async {
    final m = await _request(<String, dynamic>{
      '@type': 'sendMessage',
      'chat_id': toChatId,
      'input_message_content': <String, dynamic>{
        '@type': 'inputMessageContact',
        'contact': <String, dynamic>{
          '@type': 'contact',
          'phone_number': '',
          'first_name': await _userName(userId),
          'last_name': '',
          'vcard': '',
          'user_id': userId,
        },
      },
    });
    return _sent(m);
  }

  @override
  Future<void> deleteChat(int chatId) async {
    final chat = await _chat(chatId);
    final type = chat['type'];
    final t = type is Map ? type['@type'] : null;
    if (t == 'chatTypeBasicGroup' || t == 'chatTypeSupergroup') {
      try {
        await _request(<String, dynamic>{
          '@type': 'leaveChat',
          'chat_id': chatId,
        });
      } on TdError {
        // Already left.
      }
    }
    try {
      await _request(<String, dynamic>{
        '@type': 'deleteChatHistory',
        'chat_id': chatId,
        'remove_from_chat_list': true,
        'revoke': false,
      });
    } on TdError {
      if (t != 'chatTypeSupergroup') rethrow;
      // A left channel / supergroup cannot be emptied; leaving is enough.
    }
  }

  Future<ChatSummary?> _summaryOf(int chatId) async {
    final chat = await _request(<String, dynamic>{
      '@type': 'getChat',
      'chat_id': chatId,
    });
    _chats[chatId] = chat;
    return mapChat(chat, meId: await _meId(), requireMainList: false);
  }

  @override
  Future<ChatSummary?> createGroup(String title, List<int> userIds) async {
    final r = await _request(<String, dynamic>{
      '@type': 'createNewBasicGroupChat',
      'user_ids': userIds,
      'title': title,
      'message_auto_delete_time': 0,
    });
    final id = (r['chat_id'] as num?)?.toInt();
    return id == null ? null : _summaryOf(id);
  }

  @override
  Future<ChatSummary?> createChannel(String title, String description) async {
    final chat = await _request(<String, dynamic>{
      '@type': 'createNewSupergroupChat',
      'title': title,
      'is_forum': false,
      'is_channel': true,
      'description': description,
      'message_auto_delete_time': 0,
      'for_import': false,
    });
    final id = (chat['id'] as num?)?.toInt();
    return id == null ? null : _summaryOf(id);
  }

  @override
  Future<ChatSummary?> joinByLink(String link) async {
    final chat = await _request(<String, dynamic>{
      '@type': 'joinChatByInviteLink',
      'invite_link': link.trim(),
    });
    final id = (chat['id'] as num?)?.toInt();
    return id == null ? null : _summaryOf(id);
  }

  @override
  Future<LinkChatInfo?> inspectLink(TelegramLink link) async {
    try {
      switch (link) {
        case InviteLink():
          final r = await _request(<String, dynamic>{
            '@type': 'checkChatInviteLink',
            'invite_link': link.url,
          });
          final known = (r['chat_id'] as num?)?.toInt() ?? 0;
          ChatSummary? chat;
          if (known != 0) {
            try {
              chat = await _summaryOf(known);
            } on TdError {
              chat = null;
            }
          }
          final type = r['type'];
          return LinkChatInfo(
            title: '${r['title'] ?? ''}',
            description: '${r['description'] ?? ''}',
            memberCount: (r['member_count'] as num?)?.toInt() ?? 0,
            isChannel:
                type is Map && type['@type'] == 'inviteLinkChatTypeChannel',
            needsRequest: r['creates_join_request'] == true,
            isMember: chat != null,
            isPublic: r['is_public'] == true,
            chat: chat,
          );
        case PublicLink():
          final chat = await _request(<String, dynamic>{
            '@type': 'searchPublicChat',
            'username': link.username,
          });
          final id = (chat['id'] as num?)?.toInt();
          if (id == null) return null;
          _chats[id] = chat;
          final summary = mapChat(
            chat,
            meId: await _meId(),
            requireMainList: false,
          );
          final type = chat['type'];
          final t = type is Map ? '${type['@type']}' : '';
          var member = t == 'chatTypePrivate' || t == 'chatTypeSecret';
          var needsRequest = false;
          var members = 0;
          var about = '';
          final isChannel =
              t == 'chatTypeSupergroup' && type['is_channel'] == true;
          if (t == 'chatTypeSupergroup') {
            final g = await _request(<String, dynamic>{
              '@type': 'getSupergroup',
              'supergroup_id': type['supergroup_id'],
            });
            final st = g['status'];
            final s = st is Map ? '${st['@type']}' : '';
            member =
                s != 'chatMemberStatusLeft' &&
                s != 'chatMemberStatusBanned' &&
                s.isNotEmpty;
            needsRequest = g['join_by_request'] == true;
            members = (g['member_count'] as num?)?.toInt() ?? 0;
            try {
              final full = await _request(<String, dynamic>{
                '@type': 'getSupergroupFullInfo',
                'supergroup_id': type['supergroup_id'],
              });
              about = '${full['description'] ?? ''}';
            } on TdError {
              about = '';
            }
          } else if (t == 'chatTypeBasicGroup') {
            final g = await _request(<String, dynamic>{
              '@type': 'getBasicGroup',
              'basic_group_id': type['basic_group_id'],
            });
            final st = g['status'];
            final s = st is Map ? '${st['@type']}' : '';
            member =
                s != 'chatMemberStatusLeft' &&
                s != 'chatMemberStatusBanned' &&
                s.isNotEmpty;
            members = (g['member_count'] as num?)?.toInt() ?? 0;
          }
          return LinkChatInfo(
            title: '${chat['title'] ?? link.username}',
            description: about,
            memberCount: members,
            isChannel: isChannel,
            needsRequest: needsRequest,
            isMember: member,
            isPublic: true,
            chat: summary,
          );
      }
    } on TdError {
      return null;
    }
  }

  @override
  Future<(JoinOutcome, ChatSummary?)> joinFromLink(TelegramLink link) async {
    try {
      switch (link) {
        case InviteLink():
          final chat = await _request(<String, dynamic>{
            '@type': 'joinChatByInviteLink',
            'invite_link': link.url,
          });
          final id = (chat['id'] as num?)?.toInt();
          return (JoinOutcome.joined, id == null ? null : await _summaryOf(id));
        case PublicLink():
          final chat = await _request(<String, dynamic>{
            '@type': 'searchPublicChat',
            'username': link.username,
          });
          final id = (chat['id'] as num).toInt();
          await _request(<String, dynamic>{'@type': 'joinChat', 'chat_id': id});
          return (JoinOutcome.joined, await _summaryOf(id));
      }
    } on TdError catch (e) {
      // Telegram answers a join that needs approval with this error: the
      // request has been sent.
      if (e.message.contains('INVITE_REQUEST_SENT')) {
        return (JoinOutcome.requested, null);
      }
      rethrow;
    }
  }

  @override
  Future<void> addMembers(int chatId, List<int> userIds) async {
    await _request(<String, dynamic>{
      '@type': 'addChatMembers',
      'chat_id': chatId,
      'user_ids': userIds,
    });
  }

  @override
  Future<({int userId, String name})?> findBot(String username) async {
    final name = username.trim().replaceFirst('@', '');
    if (name.isEmpty) return null;
    try {
      final chat = await _request(<String, dynamic>{
        '@type': 'searchPublicChat',
        'username': name,
      });
      final type = chat['type'];
      if (type is! Map || type['@type'] != 'chatTypePrivate') return null;
      final id = (type['user_id'] as num?)?.toInt();
      if (id == null) return null;
      final u = await _request(<String, dynamic>{
        '@type': 'getUser',
        'user_id': id,
      });
      final ut = u['type'];
      if (ut is! Map || ut['@type'] != 'userTypeBot') return null;
      return (userId: id, name: '${u['first_name'] ?? name}');
    } on TdError {
      return null;
    }
  }

  // ------------------------------------------------- topics, stories, extras

  @override
  Future<bool> isForum(int chatId) async {
    final chat = await _chatMap(chatId);
    final type = chat['type'];
    if (type is! Map || type['@type'] != 'chatTypeSupergroup') return false;
    try {
      final g = await _request(<String, dynamic>{
        '@type': 'getSupergroup',
        'supergroup_id': type['supergroup_id'],
      });
      return g['is_forum'] == true;
    } on Object {
      return false;
    }
  }

  @override
  Future<List<ForumTopic>> forumTopics(int chatId) async {
    final r = await _request(<String, dynamic>{
      '@type': 'getForumTopics',
      'chat_id': chatId,
      'query': '',
      'offset_date': 0,
      'offset_message_id': 0,
      'offset_message_thread_id': 0,
      'limit': 100,
    });
    final raw = r['topics'] is List ? r['topics'] as List : const [];
    final out = <ForumTopic>[];
    for (final t in raw) {
      if (t is! Map) continue;
      final info = t['info'];
      if (info is! Map) continue;
      final id = ((info['message_thread_id'] ?? info['forum_topic_id']) as num?)
          ?.toInt();
      if (id == null) continue;
      out.add(
        ForumTopic(
          id: id,
          title: '${info['name'] ?? ''}',
          unread: (t['unread_count'] as num?)?.toInt() ?? 0,
          general: info['is_general'] == true,
        ),
      );
    }
    return out;
  }

  Future<Map<String, dynamic>> _chatMap(int chatId) async {
    final known = _chats[chatId];
    if (known != null) return known;
    final chat = await _request(<String, dynamic>{
      '@type': 'getChat',
      'chat_id': chatId,
    });
    _chats[chatId] = chat;
    return chat;
  }

  @override
  Future<List<StoryChat>> activeStories() async {
    try {
      await _request(<String, dynamic>{
        '@type': 'loadActiveStories',
        'story_list': <String, dynamic>{'@type': 'storyListMain'},
      });
    } on TdError {
      // Nothing more to load.
    }
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final out = <StoryChat>[];
    for (final e in _activeStories.entries.toList()) {
      Map<String, dynamic> chat;
      try {
        chat = await _chatMap(e.key);
      } on Object {
        continue;
      }
      final stories = e.value['stories'] is List
          ? e.value['stories'] as List
          : const [];
      var maxId = 0;
      for (final st in stories) {
        final id = st is Map ? (st['story_id'] as num?)?.toInt() ?? 0 : 0;
        if (id > maxId) maxId = id;
      }
      final read = (e.value['max_read_story_id'] as num?)?.toInt() ?? 0;
      final photo = chat['photo'];
      out.add(
        StoryChat(
          chatId: e.key,
          title: '${chat['title'] ?? ''}',
          hasUnseen: maxId > read,
          avatarFileId: photo is Map && photo['small'] is Map
              ? ((photo['small'] as Map)['id'] as num?)?.toInt()
              : null,
        ),
      );
    }
    out.sort((a, b) => a.hasUnseen == b.hasUnseen ? 0 : (a.hasUnseen ? -1 : 1));
    return out;
  }

  @override
  Future<List<StoryItem>> stories(int chatId) async {
    final entry = _activeStories[chatId];
    final raw = entry != null && entry['stories'] is List
        ? entry['stories'] as List
        : const [];
    final ids = <int>[
      for (final st in raw)
        if (st is Map && st['story_id'] is num) (st['story_id'] as num).toInt(),
    ]..sort();
    final out = <StoryItem>[];
    for (final id in ids) {
      try {
        final st = await _request(<String, dynamic>{
          '@type': 'getStory',
          'story_poster_chat_id': chatId,
          'story_id': id,
          'only_local': false,
        });
        final c = st['content'];
        if (c is! Map) continue;
        int? fileId;
        var video = false;
        if (c['@type'] == 'storyContentVideo') {
          video = true;
          final v = c['video'];
          fileId = v is Map && v['video'] is Map
              ? ((v['video'] as Map)['id'] as num?)?.toInt()
              : null;
        } else if (c['@type'] == 'storyContentPhoto') {
          final sizes = c['photo'] is Map ? (c['photo'] as Map)['sizes'] : null;
          if (sizes is List && sizes.isNotEmpty && sizes.last is Map) {
            final f = (sizes.last as Map)['photo'];
            fileId = f is Map ? (f['id'] as num?)?.toInt() : null;
          }
        }
        if (fileId == null) continue;
        final cap = st['caption'];
        final info = st['interaction_info'];
        final chosen = st['chosen_reaction_type'];
        out.add(
          StoryItem(
            id: id,
            chatId: chatId,
            fileId: fileId,
            isVideo: video,
            date: DateTime.fromMillisecondsSinceEpoch(
              ((st['date'] as num?)?.toInt() ?? 0) * 1000,
            ),
            caption: cap is Map ? '${cap['text'] ?? ''}' : '',
            canDelete: st['can_be_deleted'] == true,
            canReply: st['can_be_replied'] == true,
            canSeeViewers: st['can_get_interactions'] == true,
            canPin: st['can_toggle_is_posted_to_chat_page'] == true,
            pinned: st['is_posted_to_chat_page'] == true,
            viewCount: info is Map
                ? (info['view_count'] as num?)?.toInt() ?? 0
                : 0,
            myReaction: chosen is Map && chosen['@type'] == 'reactionTypeEmoji'
                ? '${chosen['emoji'] ?? ''}'
                : '',
          ),
        );
      } on TdError {
        continue;
      }
    }
    return out;
  }

  @override
  Future<void> markStorySeen(int chatId, int storyId) async {
    await _request(<String, dynamic>{
      '@type': 'openStory',
      'story_poster_chat_id': chatId,
      'story_id': storyId,
    });
  }

  @override
  Future<void> deleteStory(int chatId, int storyId) async {
    await _request(<String, dynamic>{
      '@type': 'deleteStory',
      'story_poster_chat_id': chatId,
      'story_id': storyId,
    });
  }

  @override
  Future<void> reactToStory(int chatId, int storyId, String? emoji) async {
    await _request(<String, dynamic>{
      '@type': 'setStoryReaction',
      'story_poster_chat_id': chatId,
      'story_id': storyId,
      'reaction_type': emoji == null
          ? null
          : <String, dynamic>{'@type': 'reactionTypeEmoji', 'emoji': emoji},
      'update_recent_reactions': true,
    });
  }

  @override
  Future<void> replyToStory(int chatId, int storyId, String text) async {
    await _request(<String, dynamic>{
      '@type': 'sendMessage',
      'chat_id': chatId,
      'reply_to': <String, dynamic>{
        '@type': 'inputMessageReplyToStory',
        'story_poster_chat_id': chatId,
        'story_id': storyId,
      },
      'input_message_content': <String, dynamic>{
        '@type': 'inputMessageText',
        'text': <String, dynamic>{'@type': 'formattedText', 'text': text},
      },
    });
  }

  @override
  Future<List<StoryViewer>> storyViewers(int chatId, int storyId) async {
    final r = await _request(<String, dynamic>{
      '@type': 'getStoryInteractions',
      'story_id': storyId,
      'query': '',
      'only_contacts': false,
      'prefer_forwards': false,
      'prefer_with_reaction': false,
      'offset': '',
      'limit': 100,
    });
    final list = r['interactions'] is List
        ? r['interactions'] as List
        : const [];
    final out = <StoryViewer>[];
    for (final i in list) {
      if (i is! Map) continue;
      final actor = i['actor_id'];
      final uid = actor is Map && actor['@type'] == 'messageSenderUser'
          ? (actor['user_id'] as num?)?.toInt()
          : null;
      if (uid == null) continue;
      final t = i['type'];
      final react =
          t is Map &&
              t['chosen_reaction_type'] is Map &&
              (t['chosen_reaction_type'] as Map)['@type'] == 'reactionTypeEmoji'
          ? '${(t['chosen_reaction_type'] as Map)['emoji'] ?? ''}'
          : '';
      out.add(
        StoryViewer(
          userId: uid,
          name: await _userName(uid),
          reaction: react,
          time: DateTime.fromMillisecondsSinceEpoch(
            ((i['interaction_date'] as num?)?.toInt() ?? 0) * 1000,
          ),
        ),
      );
    }
    return out;
  }

  @override
  Future<void> pinStory(int chatId, int storyId, {required bool pinned}) async {
    await _request(<String, dynamic>{
      '@type': 'toggleStoryIsPostedToChatPage',
      'story_poster_chat_id': chatId,
      'story_id': storyId,
      'is_posted_to_chat_page': pinned,
    });
  }

  @override
  Future<void> hideStories(int chatId, {required bool hidden}) async {
    await _request(<String, dynamic>{
      '@type': 'setChatActiveStoriesList',
      'chat_id': chatId,
      'story_list': <String, dynamic>{
        '@type': hidden ? 'storyListArchive' : 'storyListMain',
      },
    });
  }

  @override
  Future<bool> shareMyPhone(int botUserId) async {
    try {
      final me = await _request(<String, dynamic>{'@type': 'getMe'});
      final phone = '${me['phone_number'] ?? ''}';
      if (phone.isEmpty) return false;
      final chat = await _request(<String, dynamic>{
        '@type': 'createPrivateChat',
        'user_id': botUserId,
        'force': false,
      });
      await _request(<String, dynamic>{
        '@type': 'sendMessage',
        'chat_id': chat['id'],
        'input_message_content': <String, dynamic>{
          '@type': 'inputMessageContact',
          'contact': <String, dynamic>{
            '@type': 'contact',
            'phone_number': phone,
            'first_name': '${me['first_name'] ?? ''}',
            'last_name': '${me['last_name'] ?? ''}',
            'vcard': '',
            'user_id': me['id'],
          },
        },
      });
      return true;
    } on TdError {
      return false;
    }
  }

  @override
  Future<bool> allowBotWrite(int botUserId) async {
    try {
      await _request(<String, dynamic>{
        '@type': 'allowBotToSendMessages',
        'bot_user_id': botUserId,
      });
      return true;
    } on TdError {
      return false;
    }
  }

  @override
  Future<int> restoreStickerSets(List<String> names) async {
    var done = 0;
    for (final name in names) {
      try {
        final set = await _request(<String, dynamic>{
          '@type': 'searchStickerSet',
          'name': name,
        });
        await _request(<String, dynamic>{
          '@type': 'changeStickerSet',
          'set_id': set['id'],
          'is_installed': true,
          'is_archived': false,
        });
        done++;
      } on TdError {
        continue;
      }
    }
    return done;
  }

  @override
  Future<String?> transcribe(ChatMessage message) async {
    try {
      await _request(<String, dynamic>{
        '@type': 'recognizeSpeech',
        'chat_id': message.chatId,
        'message_id': message.id,
      });
    } on TdError {
      return null;
    }
    for (var i = 0; i < 12; i++) {
      final m = await _request(<String, dynamic>{
        '@type': 'getMessage',
        'chat_id': message.chatId,
        'message_id': message.id,
      });
      final c = m['content'];
      final note = c is Map ? (c['voice_note'] ?? c['video_note']) : null;
      final r = note is Map ? note['speech_recognition_result'] : null;
      if (r is Map) {
        if (r['@type'] == 'speechRecognitionResultText') {
          return '${r['text'] ?? ''}';
        }
        if (r['@type'] == 'speechRecognitionResultError') return null;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    return null;
  }

  @override
  Future<String?> miniAppUrl(int chatId) async {
    final chat = await _chatMap(chatId);
    final type = chat['type'];
    if (type is! Map || type['@type'] != 'chatTypePrivate') return null;
    final botId = (type['user_id'] as num?)?.toInt();
    if (botId == null) return null;
    try {
      final button = await _request(<String, dynamic>{
        '@type': 'getMenuButton',
        'user_id': botId,
      });
      final url = button['url'];
      if (url is! String || url.isEmpty) return null;
      return url;
    } on TdError {
      return null;
    }
  }

  @override
  Future<WebAppSession?> openWebApp(
    int chatId,
    int botUserId,
    String url,
    String title,
    Map<String, int> themeParams,
  ) async {
    try {
      final r = await _request(<String, dynamic>{
        '@type': 'openWebApp',
        'chat_id': chatId,
        'bot_user_id': botUserId,
        'url': url,
        'message_thread_id': 0,
        'parameters': <String, dynamic>{
          '@type': 'webAppOpenParameters',
          'theme': <String, dynamic>{
            '@type': 'themeParameters',
            ...themeParams,
          },
          'application_name': 'Cloudora',
          'mode': <String, dynamic>{'@type': 'webAppOpenModeFullSize'},
        },
      });
      final out = r['url'];
      final launch = r['launch_id'];
      if (out is! String || out.isEmpty || launch is! num) return null;
      return WebAppSession(url: out, launchId: launch.toInt(), title: title);
    } on TdError {
      return null;
    }
  }

  Map<String, dynamic> _invoiceOf(ChatMessage m) => <String, dynamic>{
    '@type': 'inputInvoiceMessage',
    'chat_id': m.chatId,
    'message_id': m.id,
  };

  @override
  Future<PaymentOffer?> paymentOffer(ChatMessage message) =>
      _offerFor(_invoiceOf(message));

  @override
  Future<PaymentOffer?> paymentOfferBySlug(String slug) =>
      _offerFor(<String, dynamic>{'@type': 'inputInvoiceName', 'name': slug});

  Future<PaymentOffer?> _offerFor(Map<String, dynamic> input) async {
    try {
      final r = await _request(<String, dynamic>{
        '@type': 'getPaymentForm',
        'input_invoice': input,
        'theme': null,
      });
      final info = r['product_info'];
      final title = info is Map ? '${info['title'] ?? ''}' : '';
      final description = info is Map
          ? '${info['description'] ?? ''}'.trim()
          : '';
      final type = r['type'];
      if (type is! Map) return null;
      final id = '${r['id'] ?? 0}';
      if (type['@type'] == 'paymentFormTypeStars') {
        return PaymentOffer(
          formId: id,
          title: title,
          description: description,
          currency: 'XTR',
          total: (type['star_count'] as num?)?.toInt() ?? 0,
          isStars: true,
        );
      }
      if (type['@type'] != 'paymentFormTypeRegular') return null;
      final invoice = type['invoice'];
      var total = 0;
      if (invoice is Map && invoice['price_parts'] is List) {
        for (final p in invoice['price_parts'] as List) {
          if (p is Map) total += (p['amount'] as num?)?.toInt() ?? 0;
        }
      }
      final provider = type['payment_provider'];
      final url = provider is Map && provider['@type'] == 'paymentProviderOther'
          ? '${provider['url'] ?? ''}'
          : '';
      return PaymentOffer(
        formId: id,
        title: title,
        description: description,
        currency: invoice is Map ? '${invoice['currency'] ?? ''}' : '',
        total: total,
        isStars: false,
        providerUrl: url,
      );
    } on TdError {
      return null;
    }
  }

  @override
  Future<bool> payWithStars(ChatMessage message, PaymentOffer offer) =>
      _payStars(_invoiceOf(message), offer);

  @override
  Future<bool> payWithStarsBySlug(String slug, PaymentOffer offer) => _payStars(
    <String, dynamic>{'@type': 'inputInvoiceName', 'name': slug},
    offer,
  );

  Future<bool> _payStars(Map<String, dynamic> input, PaymentOffer offer) async {
    if (!offer.isStars) return false;
    try {
      final r = await _request(<String, dynamic>{
        '@type': 'sendPaymentForm',
        'input_invoice': input,
        'payment_form_id': int.tryParse(offer.formId) ?? 0,
        'order_info_id': '',
        'shipping_option_id': '',
        'credentials': null,
        'tip_amount': 0,
      });
      return r['success'] == true;
    } on TdError {
      return false;
    }
  }

  @override
  Future<bool> sendPreparedMessage(
    int botUserId,
    String preparedId,
    int chatId,
  ) async {
    try {
      final p = await _request(<String, dynamic>{
        '@type': 'getPreparedInlineMessage',
        'bot_user_id': botUserId,
        'prepared_message_id': preparedId,
      });
      final result = p['result'];
      final rid = result is Map ? result['id'] : null;
      if (rid == null) return false;
      await _request(<String, dynamic>{
        '@type': 'sendInlineQueryResultMessage',
        'chat_id': chatId,
        'message_thread_id': 0,
        'reply_to': null,
        'options': null,
        'query_id': p['inline_query_id'],
        'result_id': '$rid',
        'hide_via_bot': false,
      });
      return true;
    } on TdError {
      return false;
    }
  }

  @override
  Future<bool> setEmojiStatusAccess(
    int botUserId, {
    required bool allowed,
  }) async {
    try {
      await _request(<String, dynamic>{
        '@type': 'toggleBotCanManageEmojiStatus',
        'bot_user_id': botUserId,
        'can_manage_emoji_status': allowed,
      });
      return true;
    } on TdError {
      return false;
    }
  }

  @override
  Future<String?> setEmojiStatus(
    String customEmojiId,
    int durationSeconds,
  ) async {
    try {
      final until = durationSeconds > 0
          ? DateTime.now().millisecondsSinceEpoch ~/ 1000 + durationSeconds
          : 0;
      await _request(<String, dynamic>{
        '@type': 'setEmojiStatus',
        'emoji_status': <String, dynamic>{
          '@type': 'emojiStatus',
          'type': <String, dynamic>{
            '@type': 'emojiStatusTypeCustomEmoji',
            'custom_emoji_id': customEmojiId,
          },
          'expiration_date': until,
        },
      });
      return null;
    } on TdError catch (e) {
      return e.message.toUpperCase().contains('PREMIUM')
          ? 'USER_DECLINED'
          : 'SERVER_ERROR';
    }
  }

  @override
  Future<ReplyKeyboard?> replyKeyboard(int chatId) async {
    try {
      final chat = await _request(<String, dynamic>{
        '@type': 'getChat',
        'chat_id': chatId,
      });
      final id = (chat['reply_markup_message_id'] as num?)?.toInt() ?? 0;
      if (id == 0) return null;
      final m = await _request(<String, dynamic>{
        '@type': 'getMessage',
        'chat_id': chatId,
        'message_id': id,
      });
      return mapReplyKeyboard(m['reply_markup']);
    } on TdError {
      return null;
    }
  }

  @override
  Future<void> sendWebAppData(
    int botUserId,
    String buttonText,
    String data,
  ) async {
    await _request(<String, dynamic>{
      '@type': 'sendWebAppData',
      'bot_user_id': botUserId,
      'button_text': buttonText,
      'data': data,
    });
  }

  @override
  Future<String?> usernameOf(int userId) async {
    try {
      final u = await _request(<String, dynamic>{
        '@type': 'getUser',
        'user_id': userId,
      });
      final names = u['usernames'];
      final active = names is Map ? names['active_usernames'] : null;
      return active is List && active.isNotEmpty ? '${active.first}' : null;
    } on TdError {
      return null;
    }
  }

  @override
  Future<InlineAnswers?> inlineQuery(
    int chatId,
    int botUserId,
    String query,
  ) async {
    try {
      final r = await _request(<String, dynamic>{
        '@type': 'getInlineQueryResults',
        'bot_user_id': botUserId,
        'chat_id': chatId,
        'user_location': null,
        'query': query,
        'offset': '',
      });
      final list = r['results'];
      final out = <InlineResult>[];
      if (list is List) {
        for (final e in list) {
          if (e is! Map) continue;
          final id = e['id'];
          if (id == null) continue;
          final type = '${e['@type'] ?? ''}'.replaceFirst(
            'inlineQueryResult',
            '',
          );
          final title = '${e['title'] ?? ''}'.trim();
          out.add(
            InlineResult(
              id: '$id',
              title: title.isEmpty ? '[$type]' : title,
              description: '${e['description'] ?? ''}'.trim(),
            ),
          );
        }
      }
      return InlineAnswers(
        queryId: '${r['inline_query_id'] ?? 0}',
        results: out,
      );
    } on TdError {
      return null;
    }
  }

  @override
  Future<void> sendInlineResult(
    int chatId,
    String queryId,
    String resultId,
  ) async {
    await _request(<String, dynamic>{
      '@type': 'sendInlineQueryResultMessage',
      'chat_id': chatId,
      'message_thread_id': 0,
      'reply_to': null,
      'options': null,
      'query_id': queryId,
      'result_id': resultId,
      'hide_via_bot': false,
    });
  }

  @override
  Future<void> closeWebApp(int launchId) async {
    try {
      await _request(<String, dynamic>{
        '@type': 'closeWebApp',
        'web_app_launch_id': launchId,
      });
    } on TdError {
      // already closed
    }
  }

  @override
  Future<BotAnswer?> pressBotButton(
    ChatMessage message,
    BotButton button,
  ) async {
    if (button.kind != BotButtonKind.callback) return null;
    try {
      final r = await _request(<String, dynamic>{
        '@type': 'getCallbackQueryAnswer',
        'chat_id': message.chatId,
        'message_id': message.id,
        'payload': <String, dynamic>{
          '@type': 'callbackQueryPayloadData',
          'data': button.data,
        },
      });
      return BotAnswer(
        text: '${r['text'] ?? ''}',
        alert: r['show_alert'] == true,
        url: '${r['url'] ?? ''}',
      );
    } on TdError {
      return null;
    }
  }

  @override
  Future<void> dispose() async {
    for (final t in _actionTimers.values) {
      t.cancel();
    }
    _actionTimers.clear();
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

  final _userUsernames = <int, String>{};

  Future<String> _userName(int id) async {
    final cached = _userNames[id];
    if (cached != null) return cached;
    try {
      final u = await _request(<String, dynamic>{
        '@type': 'getUser',
        'user_id': id,
      });
      final name = '${u['first_name'] ?? ''} ${u['last_name'] ?? ''}'.trim();
      final un = u['usernames'];
      final active = un is Map ? un['active_usernames'] : null;
      if (active is List && active.isNotEmpty && active.first is String) {
        _userUsernames[id] = active.first as String;
      }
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

  Future<ChatMessage?> _map(Map<String, dynamic> message) async => mapMessage(
    message,
    senderName: await _senderName(message),
    forwardedFrom: await _forwardedFrom(message),
  );

  /// The name a forwarded message came from, or `null` when it is not one.
  Future<String?> _forwardedFrom(Map<String, dynamic> message) async {
    final info = message['forward_info'];
    final origin = info is Map ? info['origin'] : null;
    if (origin is! Map) return null;
    switch (origin['@type']) {
      case 'messageOriginUser':
        final id = origin['sender_user_id'];
        return id is int ? _userName(id) : '';
      case 'messageOriginHiddenUser':
        return '${origin['sender_name'] ?? ''}';
      case 'messageOriginChat':
        final id = origin['sender_chat_id'];
        return id is int ? '${_chats[id]?['title'] ?? ''}' : '';
      case 'messageOriginChannel':
        final id = origin['chat_id'];
        return id is int ? '${_chats[id]?['title'] ?? ''}' : '';
    }
    return '';
  }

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
        case 'updateChatAction':
          await _onChatAction(u);
        case 'updateChatActiveStories':
          final a = u['active_stories'];
          if (a is Map && a['chat_id'] is num) {
            final cid = (a['chat_id'] as num).toInt();
            final list = a['stories'];
            if (list is List && list.isNotEmpty) {
              _activeStories[cid] = a.cast<String, dynamic>();
            } else {
              _activeStories.remove(cid);
            }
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
            if (msg != null && !_events.isClosed) {
              _events.add(MessageChanged(msg));
            }
          }
        case 'updateNewMessage':
          final m = u['message'];
          if (m is Map) {
            final msg = await _map(m.cast<String, dynamic>());
            if (msg != null && !_events.isClosed) {
              _events.add(MessageAdded(msg));
            }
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
            if (msg != null && !_events.isClosed) {
              _events.add(MessageChanged(msg));
            }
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
    int topicId = 0,
  }) async {
    var best = <Map<String, dynamic>>[];
    for (var attempt = 0; attempt < 4; attempt++) {
      final r = await _request(
        topicId != 0
            ? <String, dynamic>{
                '@type': 'getMessageThreadHistory',
                'chat_id': chatId,
                'message_id': topicId,
                'from_message_id': beforeMessageId,
                'offset': 0,
                'limit': limit,
              }
            : <String, dynamic>{
                '@type': 'getChatHistory',
                'chat_id': chatId,
                'from_message_id': beforeMessageId,
                'offset': 0,
                'limit': limit,
                'only_local': false,
              },
      );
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
  Future<ChatMessage> sendText(
    int chatId,
    String text, {
    int? replyTo,
    bool noLinkPreview = false,
  }) async {
    final m = await _request(<String, dynamic>{
      '@type': 'sendMessage',
      'chat_id': chatId,
      if (replyTo != null) 'reply_to': _reply(replyTo),
      'input_message_content': <String, dynamic>{
        '@type': 'inputMessageText',
        'text': await _formatted(text),
        if (noLinkPreview)
          'link_preview_options': <String, dynamic>{
            '@type': 'linkPreviewOptions',
            'is_disabled': true,
          },
      },
    });
    return _sent(m);
  }

  /// Plain text as `formattedText`; text with composer markers (`**bold**`
  /// ...) goes through TDLib's HTML parser. A parse failure sends it plain.
  Future<Map<String, dynamic>> _formatted(String text) async {
    final html = markersToHtml(text);
    if (html != null) {
      try {
        final r = await _request(<String, dynamic>{
          '@type': 'parseTextEntities',
          'text': html,
          'parse_mode': <String, dynamic>{'@type': 'textParseModeHTML'},
        });
        if (r['@type'] == 'formattedText') return r;
      } on Object {
        // Send as typed.
      }
    }
    return <String, dynamic>{'@type': 'formattedText', 'text': text};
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
        'text': await _formatted(text),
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
  Future<void> deleteMessages(
    int chatId,
    List<int> messageIds, {
    required bool revoke,
  }) async {
    await _request(<String, dynamic>{
      '@type': 'deleteMessages',
      'chat_id': chatId,
      'message_ids': messageIds,
      'revoke': revoke,
    });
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
    int toChatId, {
    bool asCopy = false,
  }) async {
    await _request(<String, dynamic>{
      '@type': 'forwardMessages',
      'chat_id': toChatId,
      'from_chat_id': fromChatId,
      'message_ids': messageIds,
      'send_copy': asCopy,
      'remove_caption': false,
    });
  }

  @override
  Future<ChatMessage?> pinnedMessage(int chatId) async {
    try {
      final m = await _request(<String, dynamic>{
        '@type': 'getChatPinnedMessage',
        'chat_id': chatId,
      });
      return _map(m);
    } on TdError {
      return null;
    }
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
    if (out is! String || out.isEmpty) {
      throw const TdError(500, 'Empty translation');
    }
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
      var full = <String, dynamic>{};
      try {
        full = await _request(<String, dynamic>{
          '@type': 'getSupergroupFullInfo',
          'supergroup_id': id,
        });
      } on Object {
        // Some channels refuse full info; the basic details still show.
      }
      return ChatDetails(
        title: title,
        description: '${full['description'] ?? ''}',
        memberCount:
            (full['member_count'] as num?)?.toInt() ??
            (g['member_count'] as num?)?.toInt() ??
            0,
        rights: rightsOf(g['status']),
        slowModeSeconds: (full['slow_mode_delay'] as num?)?.toInt() ?? 0,
        protectedContent: chat['has_protected_content'] == true,
        canToggleProtected: _isCreator(g['status']),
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
        protectedContent: chat['has_protected_content'] == true,
        canToggleProtected: _isCreator(g['status']),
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
  Future<String?> messageLink(int chatId, int messageId) async {
    try {
      final r = await _request(<String, dynamic>{
        '@type': 'getMessageLink',
        'chat_id': chatId,
        'message_id': messageId,
        'media_timestamp': 0,
        'for_album': false,
        'in_message_thread': false,
      });
      final link = r['link'];
      return link is String && link.isNotEmpty ? link : null;
    } on Object {
      return null;
    }
  }

  @override
  Future<ShareSource?> openShare(ChatAttachment a) async {
    try {
      return await _streamer.openShareFile(
        a.fileId,
        size: a.size,
        mime: a.mime,
      );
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

  final _actionTimers = <int, Timer>{};

  Future<void> _onChatAction(Map<String, dynamic> u) async {
    final chatId = u['chat_id'];
    if (chatId is! int || _events.isClosed) return;
    final action = u['action'];
    final type = action is Map ? action['@type'] : null;
    final kind = switch (type) {
      'chatActionTyping' => ChatActionKind.typing,
      'chatActionRecordingVoiceNote' => ChatActionKind.recordingVoice,
      'chatActionRecordingVideo' ||
      'chatActionRecordingVideoNote' => ChatActionKind.recordingVideo,
      'chatActionUploadingPhoto' ||
      'chatActionUploadingVideo' ||
      'chatActionUploadingDocument' ||
      'chatActionUploadingVoiceNote' ||
      'chatActionUploadingVideoNote' => ChatActionKind.uploading,
      'chatActionChoosingSticker' => ChatActionKind.choosingSticker,
      _ => null,
    };
    _actionTimers.remove(chatId)?.cancel();
    if (kind == null) {
      _events.add(ChatActionChanged(chatId, null));
      return;
    }
    String? who;
    final chat = _chats[chatId];
    final ct = chat?['type'];
    final isPrivate =
        ct is Map &&
        (ct['@type'] == 'chatTypePrivate' || ct['@type'] == 'chatTypeSecret');
    final sender = u['sender_id'];
    if (!isPrivate && sender is Map && sender['user_id'] is int) {
      try {
        who = await _userName(sender['user_id'] as int);
      } on Object {
        who = null;
      }
    }
    if (_events.isClosed) return;
    _events.add(ChatActionChanged(chatId, kind, who));
    // Telegram sends no "stopped" when the action simply times out.
    _actionTimers[chatId] = Timer(const Duration(seconds: 6), () {
      _actionTimers.remove(chatId);
      if (!_events.isClosed) _events.add(ChatActionChanged(chatId, null));
    });
  }

  @override
  Future<void> setTyping(int chatId) async {
    try {
      await _request(<String, dynamic>{
        '@type': 'sendChatAction',
        'chat_id': chatId,
        'action': <String, dynamic>{'@type': 'chatActionTyping'},
      });
    } on Object {
      // Typing marks are a nicety.
    }
  }

  @override
  Future<ChatStatus?> chatStatus(ChatSummary chat) async {
    try {
      if (chat.kind == ChatKind.person && chat.userId != null && !chat.secret) {
        return ChatStatus(profile: await contactProfile(chat.id));
      }
      if (chat.kind == ChatKind.group || chat.kind == ChatKind.channel) {
        final d = await details(chat.id);
        return ChatStatus(memberCount: d.memberCount);
      }
    } on Object {
      // No status line.
    }
    return null;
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
      String name;
      try {
        name = await _userName(uid);
      } on Object {
        name = '$uid';
      }
      if (query.isNotEmpty &&
          !name.toLowerCase().contains(query.toLowerCase())) {
        continue;
      }
      out.add(
        ChatMember(
          userId: uid,
          name: name,
          role: _role(m['status']),
          username: _userUsernames[uid],
        ),
      );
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

  static bool _isCreator(Object? status) =>
      status is Map && status['@type'] == 'chatMemberStatusCreator';

  @override
  Future<void> setProtectedContent(int chatId, bool on) async {
    await _request(<String, dynamic>{
      '@type': 'toggleChatHasProtectedContent',
      'chat_id': chatId,
      'has_protected_content': on,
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
  Future<({ChatSummary chat, ForumTopic topic})?> commentThread(
    int chatId,
    int messageId,
  ) async {
    try {
      final r = await _request(<String, dynamic>{
        '@type': 'getMessageThread',
        'chat_id': chatId,
        'message_id': messageId,
      });
      final discussion = (r['chat_id'] as num?)?.toInt();
      final thread = (r['message_thread_id'] as num?)?.toInt();
      if (discussion == null || thread == null) return null;
      final summary = await _summaryOf(discussion);
      if (summary == null) return null;
      return (chat: summary, topic: ForumTopic(id: thread, title: ''));
    } on TdError {
      return null;
    }
  }

  @override
  Future<bool> canPostStory() async {
    final me = await _meId();
    if (me == null) return false;
    try {
      final r = await _request(<String, dynamic>{
        '@type': 'canPostStory',
        'chat_id': me,
      });
      return r['@type'] == 'canPostStoryResultOk';
    } on Object {
      return false;
    }
  }

  @override
  Future<void> postStory({
    required String path,
    required String caption,
    required StoryAudience audience,
    required int periodSeconds,
    required bool keepOnProfile,
    String linkUrl = '',
  }) async {
    final me = await _meId();
    if (me == null) throw const TdError(400, 'No account');
    if (!const {21600, 43200, 86400, 172800}.contains(periodSeconds)) {
      throw const TdError(400, 'Bad period');
    }
    final dot = path.lastIndexOf('.');
    final ext = dot < 0 ? '' : path.substring(dot + 1).toLowerCase();
    final isVideo = const {'mp4', 'mov', 'mkv', 'webm', 'm4v'}.contains(ext);
    if (!isVideo && !_photoExtensions.contains(ext)) {
      throw const TdError(400, 'Not a photo or video');
    }
    final file = <String, dynamic>{'@type': 'inputFileLocal', 'path': path};
    Future<void> post(Object? areas) => _request(<String, dynamic>{
      '@type': 'postStory',
      'chat_id': me,
      'content': isVideo
          ? <String, dynamic>{
              '@type': 'inputStoryContentVideo',
              'video': file,
              'added_sticker_file_ids': <int>[],
              'duration': 0.0,
              'cover_frame_timestamp': 0.0,
              'is_animation': false,
            }
          : <String, dynamic>{
              '@type': 'inputStoryContentPhoto',
              'photo': file,
              'added_sticker_file_ids': <int>[],
            },
      'areas': areas,
      'caption': <String, dynamic>{'@type': 'formattedText', 'text': caption},
      'privacy_settings': switch (audience) {
        StoryAudience.everyone => <String, dynamic>{
          '@type': 'storyPrivacySettingsEveryone',
          'except_user_ids': <int>[],
        },
        StoryAudience.contacts => <String, dynamic>{
          '@type': 'storyPrivacySettingsContacts',
          'except_user_ids': <int>[],
        },
        StoryAudience.closeFriends => <String, dynamic>{
          '@type': 'storyPrivacySettingsCloseFriends',
        },
      },
      'active_period': periodSeconds,
      'from_story_full_id': null,
      'is_posted_to_chat_page': keepOnProfile,
      'protect_content': false,
    });
    final link = Uri.tryParse(linkUrl);
    if (link == null || !(link.scheme == 'https' || link.scheme == 'http')) {
      await post(null);
      return;
    }
    // A link sticker on the story; Telegram may refuse it, then post without.
    try {
      await post(<String, dynamic>{
        '@type': 'inputStoryAreas',
        'panel_areas': <Map<String, dynamic>>[
          <String, dynamic>{
            '@type': 'inputStoryArea',
            'position': <String, dynamic>{
              '@type': 'storyAreaPosition',
              'x_percentage': 50.0,
              'y_percentage': 88.0,
              'width_percentage': 60.0,
              'height_percentage': 8.0,
              'rotation_angle': 0.0,
              'corner_radius_percentage': 20.0,
            },
            'type': <String, dynamic>{
              '@type': 'inputStoryAreaTypeLink',
              'url': linkUrl,
            },
          },
        ],
      });
    } on TdError {
      await post(null);
    }
  }

  @override
  Future<List<StatRow>> chatStatistics(int chatId) async {
    final r = await _request(<String, dynamic>{
      '@type': 'getChatStatistics',
      'chat_id': chatId,
      'is_dark': false,
    });
    final out = <StatRow>[];
    for (final e in r.entries) {
      final v = e.value;
      if (v is Map && v['@type'] == 'statisticalValue') {
        out.add(
          StatRow(
            key: e.key,
            value: (v['value'] as num?)?.toDouble() ?? 0,
            previous: (v['previous_value'] as num?)?.toDouble() ?? 0,
            growth: (v['growth_rate_percentage'] as num?)?.toDouble() ?? 0,
          ),
        );
      }
    }
    return out;
  }

  @override
  Future<List<JoinRequest>> joinRequests(int chatId) async {
    final r = await _request(<String, dynamic>{
      '@type': 'getChatJoinRequests',
      'chat_id': chatId,
      'invite_link': '',
      'query': '',
      'offset_request': null,
      'limit': 100,
    });
    final list = r['requests'];
    final out = <JoinRequest>[];
    if (list is! List) return out;
    for (final e in list) {
      if (e is! Map) continue;
      final id = (e['user_id'] as num?)?.toInt() ?? 0;
      if (id == 0) continue;
      var name = '$id';
      try {
        final u = await _request(<String, dynamic>{
          '@type': 'getUser',
          'user_id': id,
        });
        final n = '${u['first_name'] ?? ''} ${u['last_name'] ?? ''}'.trim();
        if (n.isNotEmpty) name = n;
      } on Object {
        // keep the id as the name
      }
      out.add(
        JoinRequest(
          userId: id,
          name: name,
          bio: (e['bio'] as String?) ?? '',
          date: DateTime.fromMillisecondsSinceEpoch(
            ((e['date'] as num?)?.toInt() ?? 0) * 1000,
          ),
        ),
      );
    }
    return out;
  }

  @override
  Future<void> processJoinRequest(
    int chatId,
    int userId, {
    required bool approve,
  }) async {
    await _request(<String, dynamic>{
      '@type': 'processChatJoinRequest',
      'chat_id': chatId,
      'user_id': userId,
      'approve': approve,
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
  Future<AdminRights> adminRights(int chatId, int userId) async {
    final m = await _request(<String, dynamic>{
      '@type': 'getChatMember',
      'chat_id': chatId,
      'member_id': _user(userId),
    });
    final st = m['status'];
    if (st is! Map || st['@type'] != 'chatMemberStatusAdministrator') {
      return const AdminRights();
    }
    final r = st['rights'] is Map ? st['rights'] as Map : st;
    bool b(String k) => r[k] == true;
    return AdminRights(
      changeInfo: b('can_change_info'),
      deleteMessages: b('can_delete_messages'),
      inviteUsers: b('can_invite_users'),
      restrictMembers: b('can_restrict_members'),
      pinMessages: b('can_pin_messages'),
      manageVideoChats: b('can_manage_video_chats'),
      promoteMembers: b('can_promote_members'),
      anonymous: b('is_anonymous'),
      title: '${st['custom_title'] ?? ''}',
    );
  }

  @override
  Future<void> setAdminRights(
    int chatId,
    int userId,
    AdminRights rights,
  ) async {
    await _request(<String, dynamic>{
      '@type': 'setChatMemberStatus',
      'chat_id': chatId,
      'member_id': _user(userId),
      'status': <String, dynamic>{
        '@type': 'chatMemberStatusAdministrator',
        'custom_title': rights.title,
        'can_be_edited': true,
        'rights': <String, dynamic>{
          '@type': 'chatAdministratorRights',
          'can_manage_chat': true,
          'can_change_info': rights.changeInfo,
          'can_delete_messages': rights.deleteMessages,
          'can_invite_users': rights.inviteUsers,
          'can_restrict_members': rights.restrictMembers,
          'can_pin_messages': rights.pinMessages,
          'can_manage_video_chats': rights.manageVideoChats,
          'can_promote_members': rights.promoteMembers,
          'is_anonymous': rights.anonymous,
        },
      },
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
            name: '${s['name'] ?? ''}',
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
      if (format != 'stickerFormatWebp') {
        // animated formats need a player
        continue;
      }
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
    final isVideo = const {'mp4', 'mov', 'mkv', 'webm', 'm4v'}.contains(ext);
    if (!_photoExtensions.contains(ext) && !isVideo) {
      throw const TdError(400, 'Not a photo');
    }
    if (seconds < 0 || seconds > 60) throw const TdError(400, 'Bad timer');
    final selfDestruct = seconds == 0
        ? <String, dynamic>{'@type': 'messageSelfDestructTypeImmediately'}
        : <String, dynamic>{
            '@type': 'messageSelfDestructTypeTimer',
            'self_destruct_time': seconds,
          };
    if (isVideo) {
      final v = await _request(<String, dynamic>{
        '@type': 'sendMessage',
        'chat_id': chatId,
        'input_message_content': <String, dynamic>{
          '@type': 'inputMessageVideo',
          'video': <String, dynamic>{'@type': 'inputFileLocal', 'path': path},
          'added_sticker_file_ids': <int>[],
          'duration': 0,
          'width': 0,
          'height': 0,
          'supports_streaming': true,
          'caption': <String, dynamic>{'@type': 'formattedText', 'text': ''},
          'self_destruct_type': selfDestruct,
        },
      });
      return _sent(v);
    }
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
