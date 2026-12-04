import '../../domain/index/import_sources.dart';
import '../../domain/index/index_models.dart';
import 'td_transport.dart';
import 'tdlib_remote_index_source.dart';

/// [ChatFileSource] over TDLib. Only reads: `getChats`, `getChat`, `getMe`
/// and `searchChatMessages` (through [TdlibRemoteIndexSource]).
class TdlibImportGateway implements ChatFileSource {
  TdlibImportGateway(
    this._request,
    this._storageChatId,
    this._source, {
    this.maxChats = 300,
  });

  final TdRequest _request;
  final Future<int?> Function() _storageChatId;
  final TdlibRemoteIndexSource _source;
  final int maxChats;

  static const _lists = <String>['chatListMain', 'chatListArchive'];

  @override
  Future<RemoteListing> listDocuments(
    int chatId, {
    void Function(int found)? onProgress,
  }) => _source.listChatDocuments(chatId, onProgress: onProgress);

  @override
  Future<List<ImportSource>> candidates() async {
    final storage = await _storageChatId();
    int? me;
    try {
      final user = await _request(<String, dynamic>{'@type': 'getMe'});
      me = user['id'] is int ? user['id'] as int : null;
    } on TdError {
      me = null;
    }
    final ids = <int>[];
    for (final list in _lists) {
      for (var i = 0; i < 10; i++) {
        try {
          await _request(<String, dynamic>{
            '@type': 'loadChats',
            'chat_list': <String, dynamic>{'@type': list},
            'limit': 100,
          });
        } on TdError {
          break; // 404: everything is loaded
        }
      }
      try {
        final r = await _request(<String, dynamic>{
          '@type': 'getChats',
          'chat_list': <String, dynamic>{'@type': list},
          'limit': maxChats,
        });
        final found = r['chat_ids'];
        if (found is List) {
          for (final id in found.whereType<int>()) {
            if (!ids.contains(id)) ids.add(id);
          }
        }
      } on TdError {
        // skip this list
      }
    }
    final out = <ImportSource>[];
    for (final id in ids) {
      if (id == storage) continue;
      final Map<String, dynamic> chat;
      try {
        chat = await _request(<String, dynamic>{
          '@type': 'getChat',
          'chat_id': id,
        });
      } on TdError {
        continue;
      }
      final kind = importKindOf(chat['type'], me);
      if (kind == null) continue;
      out.add(ImportSource(chatId: id, title: '${chat['title']}', kind: kind));
    }
    return out;
  }
}

/// Maps a TDLib chat `type` to an [ImportKind]; null for secret chats and
/// anything else that cannot be read.
ImportKind? importKindOf(Object? type, int? meId) {
  if (type is! Map) return null;
  switch (type['@type']) {
    case 'chatTypePrivate':
      return type['user_id'] == meId
          ? ImportKind.savedMessages
          : ImportKind.person;
    case 'chatTypeBasicGroup':
      return ImportKind.group;
    case 'chatTypeSupergroup':
      return type['is_channel'] == true ? ImportKind.channel : ImportKind.group;
  }
  return null;
}
