import 'share_models.dart';

/// Talks to Telegram for sharing. Implemented over TDLib; faked in tests.
abstract interface class ShareGateway {
  /// Chats the user can send files to (people, groups, Saved Messages), most
  /// recent first. Never includes the Cloudora storage chat.
  Future<List<ShareTarget>> targets();

  /// Sends copies of [messageIds] (from [fromChatId]) to [toChatId]. Throws if
  /// Telegram refuses; nothing is deleted or changed in the source chat.
  Future<void> forward({
    required int fromChatId,
    required List<int> messageIds,
    required int toChatId,
  });
}
