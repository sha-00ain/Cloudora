import '../../domain/index/index_repositories.dart';
import 'td_transport.dart';

/// Deletes messages through TDLib `deleteMessages(chat_id, message_ids,
/// revoke)`. Used only by TrashService for confirmed, trashed records.
class TdlibRemoteDeleter implements RemoteMessageDeleter {
  TdlibRemoteDeleter(this._request);
  final TdRequest _request;

  @override
  Future<void> deleteMessages(int chatId, List<int> messageIds) async {
    if (messageIds.isEmpty) return;
    await _request(<String, dynamic>{
      '@type': 'deleteMessages',
      'chat_id': chatId,
      'message_ids': messageIds,
      'revoke': true,
    });
  }
}
