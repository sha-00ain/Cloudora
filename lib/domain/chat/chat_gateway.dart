import 'chat_models.dart';

sealed class ChatEvent {
  const ChatEvent();
}

/// A chat appeared or changed (title, last message, unread count, position).
final class ChatChanged extends ChatEvent {
  const ChatChanged(this.chat);
  final ChatSummary chat;
}

final class MessageAdded extends ChatEvent {
  const MessageAdded(this.message);
  final ChatMessage message;
}

final class MessageChanged extends ChatEvent {
  const MessageChanged(this.message);
  final ChatMessage message;
}

final class MessagesDeleted extends ChatEvent {
  const MessagesDeleted(this.chatId, this.ids);
  final int chatId;
  final List<int> ids;
}

/// A message we sent got its final id (or failed).
final class MessageSettled extends ChatEvent {
  const MessageSettled(this.oldId, this.message);
  final int oldId;
  final ChatMessage message;
}

/// The user's chat folders changed (created, renamed, reordered, deleted).
final class ChatFoldersChanged extends ChatEvent {
  const ChatFoldersChanged(this.folders);
  final List<ChatFolder> folders;
}

/// Mute duration meaning "until I unmute".
const muteForever = Duration(seconds: 2147483647);

/// Telegram chats for the full edition. Implemented over TDLib.
typedef ChatGatewayFactory = ChatGateway Function();

abstract interface class ChatGateway {
  Stream<ChatEvent> get events;

  /// Chats in the main list, newest activity first. Never includes the
  /// Cloudora storage chat (so the drive cannot be edited from the chat).
  Future<List<ChatSummary>> loadChats();

  /// The user's chat folders, in Telegram's order. Folders are created and
  /// edited in the official app; Cloudora shows them.
  List<ChatFolder> get folders;

  /// The chats in one folder, in the folder's order. Never includes the
  /// Cloudora storage chat.
  Future<List<ChatSummary>> loadFolderChats(int folderId);

  /// The user's Telegram contacts, sorted by name.
  Future<List<ContactSummary>> contacts();

  /// The private chat with [userId] (created on Telegram's side if needed).
  Future<ChatSummary?> openPrivateChat(int userId);

  /// Tells Telegram the chat is on screen (needed for live updates / read state).
  Future<void> open(int chatId);
  Future<void> close(int chatId);

  /// Up to [limit] messages older than [beforeMessageId] (0 = newest),
  /// newest first. Fewer than [limit] means the start of the chat.
  Future<List<ChatMessage>> history(
    int chatId, {
    int beforeMessageId = 0,
    int limit = 40,
  });

  Future<ChatMessage> sendText(int chatId, String text, {int? replyTo});
  Future<ChatMessage> sendFile(
    int chatId,
    String path, {
    String caption = '',
    int? replyTo,
  });

  /// Changes the text of a message the user sent. Returns the new version.
  Future<ChatMessage> editText(int chatId, int messageId, String text);

  /// Messages of one chat that contain [query], newest first.
  Future<List<ChatMessage>> search(int chatId, String query, {int limit = 50});

  Future<void> markRead(int chatId, List<int> messageIds);

  /// Deletes messages the user sent, for everyone.
  Future<void> deleteOwn(int chatId, List<int> messageIds);

  /// Downloads a file to Telegram's cache and returns its local path, or null
  /// when it could not be fetched.
  Future<String?> localPath(int fileId, {bool wait = true});

  /// Mutes the chat for [muteFor] ([muteForever] for good); `null` unmutes.
  /// Other notification settings of the chat are kept.
  Future<void> setMuted(int chatId, Duration? muteFor);

  /// Pins or unpins the chat in the main list. Telegram limits the number of
  /// pinned chats and refuses more; that surfaces as an exception.
  Future<void> setPinned(int chatId, bool pinned);

  /// Schedules a text message for [sendAt]. It is sent by Telegram's servers,
  /// so it goes out even when the app is closed.
  Future<ScheduledMessage> scheduleText(
    int chatId,
    String text,
    DateTime sendAt, {
    int? replyTo,
  });

  /// Messages scheduled in the chat, soonest first.
  Future<List<ScheduledMessage>> scheduled(int chatId);

  Future<void> deleteScheduled(int chatId, List<int> messageIds);

  /// Stops listening to Telegram updates.
  Future<void> dispose();
}
