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
class TdlibRemoteIndexSource implements RemoteIndexSource {
  TdlibRemoteIndexSource({
    required TdRequest request,
    required IndexMetaStore meta,
  }) : _request = request,
       _meta = meta;

  static const String storageChatKey = 'storage_chat_id';
  static const String storageChatTitle = 'Cloudora';
  static const int _pageSize = 100;
  static const int _maxPages = 100000;

  final TdRequest _request;
  final IndexMetaStore _meta;

  /// The storage chat recorded in the index, if any.
  Future<int?> storedChatId() async {
    final raw = await _meta.read(storageChatKey);
    return raw == null ? null : int.tryParse(raw);
  }

  /// Creates the private storage channel and records it. Returns the existing
  /// one instead when a stored chat is still reachable, so calling this twice
  /// never creates two channels.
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
  Future<List<StorageChatCandidate>> discoverCandidates() async {
    final found = await _request(<String, dynamic>{
      '@type': 'searchChatsOnServer',
      'query': storageChatTitle,
      'limit': 20,
    });
    final ids = found['chat_ids'];
    if (ids is! List) return const [];
    final result = <StorageChatCandidate>[];
    for (final id in ids.whereType<int>()) {
      final chat = await _request(<String, dynamic>{
        '@type': 'getChat',
        'chat_id': id,
      });
      final type = chat['type'];
      final isChannel =
          type is Map &&
          type['@type'] == 'chatTypeSupergroup' &&
          type['is_channel'] == true;
      if (isChannel && chat['title'] == storageChatTitle) {
        result.add(StorageChatCandidate(id, '${chat['title']}'));
      }
    }
    return result;
  }

  /// Records a user-confirmed chat as the storage chat.
  Future<void> adoptStorageChat(int chatId) async {
    if (!await _chatExists(chatId)) {
      throw const StorageChatMissingException('That chat is not available.');
    }
    await _meta.write(storageChatKey, '$chatId');
  }

  Future<bool> _chatExists(int chatId) async {
    try {
      await _request(<String, dynamic>{'@type': 'getChat', 'chat_id': chatId});
      return true;
    } on TdError catch (e) {
      if (e.code == 400 || e.code == 404) return false;
      rethrow;
    }
  }

  @override
  Future<RemoteListing> listAll({void Function(int found)? onProgress}) async {
    final chatId = await storedChatId();
    if (chatId == null || !await _chatExists(chatId)) {
      throw const StorageChatMissingException(
        'The Cloudora storage chat is not set up or no longer exists.',
      );
    }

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
        final file = m is Map<String, dynamic> ? _parse(chatId, m) : null;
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

  RemoteFile? _parse(int chatId, Map<String, dynamic> message) {
    if (message['sending_state'] != null) return null; // not sent yet
    final id = message['id'];
    final content = message['content'];
    if (id is! int ||
        content is! Map ||
        content['@type'] != 'messageDocument') {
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
}

/// A chat the user may choose to adopt as the Cloudora storage channel.
final class StorageChatCandidate {
  const StorageChatCandidate(this.chatId, this.title);

  final int chatId;
  final String title;
}
