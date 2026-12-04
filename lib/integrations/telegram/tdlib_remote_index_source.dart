import '../../domain/index/index_exceptions.dart';
import '../../domain/index/index_models.dart';
import '../../domain/index/index_repositories.dart';
import 'td_transport.dart';

/// Lists the document messages of Cloudora's private storage channel.
///
/// Read-only by construction: the only TDLib requests issued here are
/// `getChat`, `searchChatsOnServer`, `searchChatMessages` and (once, on
/// explicit request) `createNewSupergroupChat`. Request and field names were
/// checked against td_api.tl of the pinned TDLib commit.
class TdlibRemoteIndexSource implements RemoteStorage {
  TdlibRemoteIndexSource({
    required TdRequest request,
    required IndexMetaStore meta,
    this.retryDelay = const Duration(seconds: 1),
  }) : _request = request,
       _meta = meta;

  static const String storageChatKey = 'storage_chat_id';
  static const String storageChatTitle = 'Cloudora';
  static const int _pageSize = 100;
  static const int _maxPages = 100000;

  final TdRequest _request;
  final IndexMetaStore _meta;

  /// Pause between "chat not found" retries (zero in tests).
  final Duration retryDelay;

  /// The storage chat recorded in the index, if any.
  @override
  Future<int?> storedChatId() async {
    final raw = await _meta.read(storageChatKey);
    return raw == null ? null : int.tryParse(raw);
  }

  /// Creates the private storage channel and records it. Returns the existing
  /// one instead when a stored chat is still reachable, so calling this twice
  /// never creates two channels.
  @override
  Future<int> createStorageChat() async {
    final existing = await storedChatId();
    if (existing != null && await _chatExists(existing)) return existing;
    final chat = await _request(<String, dynamic>{
      '@type': 'createNewSupergroupChat',
      'title': storageChatTitle,
      'is_forum': false,
      'is_channel': true,
      'description':
          'Private file storage used by the Cloudora app. Do not delete.',
      'message_auto_delete_time': 0,
      'for_import': false,
    });
    final id = chat['id'];
    if (id is! int) {
      throw const IndexFormatException('Telegram returned no chat id.');
    }
    await _meta.write(storageChatKey, '$id');
    return id;
  }

  /// Channels titled "Cloudora" that the user could adopt after a reinstall.
  /// Nothing is adopted automatically.
  @override
  Future<List<StorageChatCandidate>> discoverCandidates() async {
    await _loadChatLists();
    final all = <int>{};
    for (final list in _lists) {
      try {
        final r = await _request(<String, dynamic>{
          '@type': 'getChats',
          'chat_list': <String, dynamic>{'@type': list},
          'limit': 1000,
        });
        final ids = r['chat_ids'];
        if (ids is List) all.addAll(ids.whereType<int>());
      } on TdError {
        // try the other sources
      }
    }
    for (final type in const ['searchChats', 'searchChatsOnServer']) {
      try {
        final r = await _request(<String, dynamic>{
          '@type': type,
          'query': storageChatTitle,
          'limit': 50,
        });
        final ids = r['chat_ids'];
        if (ids is List) all.addAll(ids.whereType<int>());
      } on TdError {
        // try the other sources
      }
    }
    lastDiscoveryCount = all.length;
    final result = <StorageChatCandidate>[];
    for (final id in all) {
      final Map<String, dynamic> chat;
      try {
        chat = await _request(<String, dynamic>{
          '@type': 'getChat',
          'chat_id': id,
        });
      } on TdError {
        continue;
      }
      final type = chat['type'];
      final isChannel =
          type is Map &&
          type['@type'] == 'chatTypeSupergroup' &&
          type['is_channel'] == true;
      final title = '${chat['title']}'.trim().toLowerCase();
      if (isChannel && title == storageChatTitle.toLowerCase()) {
        result.add(StorageChatCandidate(id, '${chat['title']}'));
      }
    }
    return result;
  }

  /// Records a user-confirmed chat as the storage chat.
  @override
  Future<void> adoptStorageChat(int chatId) async {
    if (!await _chatExists(chatId)) {
      throw const StorageChatMissingException('That chat is not available.');
    }
    await _meta.write(storageChatKey, '$chatId');
  }

  /// Whether TDLib knows the chat. Right after a restart TDLib may not have
  /// loaded its chat list yet and answers "chat not found" for a chat that
  /// exists, so a miss loads the chat lists and tries again before giving up.
  Future<bool> _chatExists(int chatId) async {
    for (var attempt = 0; attempt < 4; attempt++) {
      try {
        await _request(<String, dynamic>{
          '@type': 'getChat',
          'chat_id': chatId,
        });
        return true;
      } on TdError catch (e) {
        if (e.code != 400 && e.code != 404) rethrow;
        if (attempt == 3) return false;
        if (attempt == 0) await _loadChatLists();
        await Future<void>.delayed(retryDelay);
      }
    }
    return false;
  }

  static const _lists = <String>['chatListMain', 'chatListArchive'];

  /// Asks TDLib to load the whole main and archive chat lists (404 = done).
  Future<void> _loadChatLists() async {
    for (final list in _lists) {
      for (var i = 0; i < 30; i++) {
        try {
          await _request(<String, dynamic>{
            '@type': 'loadChats',
            'chat_list': <String, dynamic>{'@type': list},
            'limit': 100,
          });
        } on TdError {
          break; // 404: everything is loaded (or the list is unavailable)
        }
      }
    }
  }

  /// How many chats the last [discoverCandidates] looked at (for diagnostics).
  int lastDiscoveryCount = 0;

  @override
  Future<RemoteListing> listAll({void Function(int found)? onProgress}) async {
    final chatId = await storedChatId();
    if (chatId == null || !await _chatExists(chatId)) {
      throw const StorageChatMissingException(
        'The Cloudora storage chat is not set up or no longer exists.',
      );
    }

    return listChatDocuments(chatId, onProgress: onProgress);
  }

  /// All document messages of [chatId], newest first. Used for the storage
  /// chat and for chats the user imported files from.
  Future<RemoteListing> listChatDocuments(
    int chatId, {
    void Function(int found)? onProgress,
  }) async {
    final files = <RemoteFile>[];
    var from = 0;
    var complete = false;
    for (var page = 0; page < _maxPages; page++) {
      final response = await _request(<String, dynamic>{
        '@type': 'searchChatMessages',
        'chat_id': chatId,
        'query': '',
        'from_message_id': from,
        'offset': 0,
        'limit': _pageSize,
        'filter': <String, dynamic>{'@type': 'searchMessagesFilterDocument'},
      });
      final messages = response['messages'];
      if (messages is! List) {
        throw const IndexFormatException('Unexpected search response.');
      }
      for (final m in messages) {
        final file = m is Map<String, dynamic>
            ? parseDocumentMessage(chatId, m)
            : null;
        if (file != null) files.add(file);
      }
      onProgress?.call(files.length);

      final next = response['next_from_message_id'];
      if (messages.isEmpty || next is! int || next == 0) {
        complete = true;
        break;
      }
      if (next == from) break; // no progress: report as incomplete
      from = next;
    }
    return RemoteListing(chatId: chatId, files: files, complete: complete);
  }
}

/// Reads a `message` holding a document. Returns `null` for anything else
/// and for messages that are still being sent.
RemoteFile? parseDocumentMessage(int chatId, Map<String, dynamic> message) {
  if (message['sending_state'] != null) return null; // not sent yet
  final id = message['id'];
  final content = message['content'];
  if (id is! int || content is! Map || content['@type'] != 'messageDocument') {
    return null;
  }
  final document = content['document'];
  if (document is! Map) return null;
  final file = document['document'];
  if (file is! Map) return null;
  final remote = file['remote'];
  final caption = content['caption'];
  final size = file['size'];
  final date = message['date'];
  return RemoteFile(
    key: RemoteKey(chatId, id),
    uniqueId: remote is Map && remote['unique_id'] is String
        ? remote['unique_id'] as String
        : '',
    fileName: document['file_name'] is String
        ? document['file_name'] as String
        : '',
    size: size is int ? size : 0,
    mimeType: document['mime_type'] is String
        ? document['mime_type'] as String
        : '',
    caption: caption is Map && caption['text'] is String
        ? caption['text'] as String
        : '',
    date: DateTime.fromMillisecondsSinceEpoch(
      (date is int ? date : 0) * 1000,
      isUtc: true,
    ),
  );
}
