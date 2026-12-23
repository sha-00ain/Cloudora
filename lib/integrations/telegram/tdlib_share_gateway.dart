import '../../domain/sharing/share_models.dart';
import '../../domain/sharing/share_ports.dart';
import 'td_transport.dart';

/// [ShareGateway] over TDLib. Files are forwarded as copies without their
/// caption: Cloudora keeps the folder path in the caption and it must not
/// reach other people, and a copy does not reveal the private storage channel.
class TdlibShareGateway implements ShareGateway {
  TdlibShareGateway(this._request, this._storageChatId, {this.maxChats = 300});

  final TdRequest _request;
  final Future<int?> Function() _storageChatId;
  final int maxChats;

  static const _lists = <String>['chatListMain', 'chatListArchive'];

  @override
  Future<List<ShareTarget>> targets() async {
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
          break; // 404: loaded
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
    final result = <ShareTarget>[];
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
      final type = chat['type'];
      if (type is! Map) continue;
      final title = '${chat['title']}';
      switch (type['@type']) {
        case 'chatTypePrivate':
          result.add(
            ShareTarget(
              chatId: id,
              title: title,
              kind: type['user_id'] == me
                  ? ShareKind.savedMessages
                  : ShareKind.person,
            ),
          );
        case 'chatTypeBasicGroup':
          result.add(
            ShareTarget(chatId: id, title: title, kind: ShareKind.group),
          );
        case 'chatTypeSupergroup':
          // Broadcast channels are not shared to: only admins could post.
          if (type['is_channel'] != true) {
            result.add(
              ShareTarget(chatId: id, title: title, kind: ShareKind.group),
            );
          }
      }
    }
    return result;
  }

  @override
  Future<void> forward({
    required int fromChatId,
    required List<int> messageIds,
    required int toChatId,
  }) async {
    final r = await _request(<String, dynamic>{
      '@type': 'forwardMessages',
      'chat_id': toChatId,
      'from_chat_id': fromChatId,
      'message_ids': messageIds,
      'send_copy': true,
      'remove_caption': true,
    });
    final sent = r['messages'];
    if (sent is List && sent.isNotEmpty && sent.every((m) => m == null)) {
      throw const TdError(400, 'Telegram did not send the files');
    }
  }
}
