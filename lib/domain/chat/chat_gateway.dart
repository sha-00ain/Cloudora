import '../preview/media_streamer.dart';
import '../preview/share_source.dart';
import 'chat_models.dart';
import 'telegram_link.dart';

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

/// What someone is doing in a chat right now ("typing…"); [kind] is `null`
/// when they stopped.
final class ChatActionChanged extends ChatEvent {
  const ChatActionChanged(this.chatId, this.kind, [this.who]);
  final int chatId;
  final ChatActionKind? kind;

  /// The person's name in groups; `null` in a private chat.
  final String? who;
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
  ///
  /// With [topicId] (a forum topic's root message id) only that topic's
  /// messages are returned.
  Future<List<ChatMessage>> history(
    int chatId, {
    int beforeMessageId = 0,
    int limit = 40,
    int topicId = 0,
  });

  Future<ChatMessage> sendText(
    int chatId,
    String text, {
    int? replyTo,
    bool noLinkPreview = false,
  });
  Future<ChatMessage> sendFile(
    int chatId,
    String path, {
    String caption = '',
    int? replyTo,
  });

  /// Changes the text of a message the user sent. Returns the new version.
  Future<ChatMessage> editText(int chatId, int messageId, String text);

  /// Messages of one chat that contain [query], newest first. With a [filter]
  /// other than `all`, only that kind of message; the query may then be empty.
  Future<List<ChatMessage>> search(
    int chatId,
    String query, {
    int limit = 50,
    MessageFilter filter = MessageFilter.all,
  });

  Future<void> markRead(int chatId, List<int> messageIds);

  /// Deletes messages the user sent, for everyone.
  Future<void> deleteOwn(int chatId, List<int> messageIds);

  /// Deletes messages; [revoke] removes them for everyone, otherwise only
  /// from this account.
  Future<void> deleteMessages(
    int chatId,
    List<int> messageIds, {
    required bool revoke,
  });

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

  /// Forwards messages to another chat.
  /// Forwards messages; with [asCopy] they arrive without "Forwarded from".
  Future<void> forward(
    int fromChatId,
    List<int> messageIds,
    int toChatId, {
    bool asCopy = false,
  });

  /// Pins or unpins a message in its chat (needs the right to do so there).
  /// The latest pinned message of the chat, or `null`.
  Future<ChatMessage?> pinnedMessage(int chatId);

  Future<void> setMessagePinned(int chatId, int messageId, bool pinned);

  /// Adds or removes the user's emoji reaction on a message.
  Future<void> react(
    int chatId,
    int messageId,
    String emoji, {
    required bool add,
  });

  /// Moves a chat to the archive or back to the main list.
  Future<void> setArchived(int chatId, bool archived);

  /// The archived chats, newest first.
  Future<List<ChatSummary>> archivedChats();

  /// Marks the chat unread (a flag only) or removes that mark.
  Future<void> markUnread(int chatId, bool unread);

  /// Clears the chat's history. [forEveryone] also removes it for the other
  /// side where Telegram allows it; the chat itself stays in the list.
  Future<void> clearHistory(int chatId, {bool forEveryone = false});

  /// Saves the unsent text of the message box; empty removes the draft.
  Future<void> setDraft(int chatId, String text);

  /// Sets the chat's auto-delete timer; `null` turns it off.
  Future<void> setAutoDelete(int chatId, Duration? after);

  /// Translates [text] into [languageCode] with Telegram's translator.
  Future<String> translate(String text, String languageCode);

  /// The user's own "Saved Messages" chat id, or null when unknown.
  Future<int?> savedMessagesId();

  /// Whether notifications are muted by default for a kind of chat.
  Future<bool> scopeMuted(NotifyScope scope);
  Future<void> setScopeMuted(NotifyScope scope, bool muted);

  /// Sends a poll (anonymous, regular or multiple answers).
  Future<ChatMessage> sendPoll(
    int chatId,
    String question,
    List<String> options, {
    bool anonymous = true,
    bool multiple = false,
  });

  /// Sends a contact card.
  Future<ChatMessage> sendContact(
    int chatId, {
    required String phone,
    required String firstName,
    String lastName = '',
  });

  /// Details of a group or channel, including what the user may do there.
  Future<ChatDetails> details(int chatId);

  /// Name, username, phone, bio and online status of the other person in a
  /// private chat (what Telegram shows when you tap their photo).
  Future<ContactProfile> contactProfile(int chatId);

  /// Tells the chat's other members that the user is typing.
  Future<void> setTyping(int chatId);

  /// Status line for the chat header; `null` when there is nothing to show.
  Future<ChatStatus?> chatStatus(ChatSummary chat);

  /// Blocks or unblocks a person (Telegram's block list).
  Future<void> setBlocked(int userId, {required bool blocked});

  /// A local URL to play [a] while it is still downloading (seeking works), or
  /// `null` when streaming is not available (then download first).
  Future<MediaStream?> openStream(ChatAttachment a);

  /// A t.me link to a message, or null when Telegram offers none (private
  /// chats, secret chats).
  Future<String?> messageLink(int chatId, int messageId);

  /// A download source for a chat attachment (any media type), or null.
  Future<ShareSource?> openShare(ChatAttachment a);

  /// Current download state of a file, without waiting.
  Future<FileProgress> fileProgress(int fileId);

  /// Starts downloading [fileId] in the background (visible in the download
  /// manager) and returns at once.
  Future<void> startDownload(int fileId);

  /// Stops an unfinished download.
  Future<void> cancelDownload(int fileId);

  /// Members of a group or channel (first [limit]; [query] filters by name).
  Future<List<ChatMember>> members(
    int chatId, {
    String query = '',
    int limit = 200,
  });

  /// Leaves a group or channel.
  Future<void> leave(int chatId);

  /// Changes the title / description (needs the right to do so).
  Future<void> setTitle(int chatId, String title);
  Future<void> setDescription(int chatId, String description);

  /// Removes a member from the group ([ban] also blocks them from returning)
  /// or lifts a ban again.
  Future<void> removeMember(int chatId, int userId, {bool ban = false});
  Future<void> unbanMember(int chatId, int userId);

  /// Sets the slow-mode delay of a supergroup; zero turns it off.
  Future<void> setSlowMode(int chatId, int seconds);

  /// Owner only: stop members forwarding or saving this chat's messages.
  Future<void> setProtectedContent(int chatId, bool on);

  /// Where the comments of a channel post live: the linked discussion group
  /// and the thread (root message) inside it. `null` when comments are off.
  Future<({ChatSummary chat, ForumTopic topic})?> commentThread(
    int chatId,
    int messageId,
  );

  /// Summary numbers of a group or channel (admins only; throws when refused).
  Future<List<StatRow>> chatStatistics(int chatId);

  /// People waiting to join (needs the right to invite).
  Future<List<JoinRequest>> joinRequests(int chatId);

  /// Lets a waiting person in, or turns them away.
  Future<void> processJoinRequest(
    int chatId,
    int userId, {
    required bool approve,
  });

  /// A new invite link for the chat (needs the right to invite).
  Future<String> createInviteLink(int chatId);

  /// Starts an end-to-end encrypted secret chat with [userId].
  Future<ChatSummary?> createSecretChat(int userId);

  /// One step of Telegram's report flow. Start with an empty [optionId]; pass
  /// back the id of the option the user picked (and [text] when asked).
  Future<ReportStep> report(
    int chatId, {
    String optionId = '',
    List<int> messageIds = const [],
    String text = '',
  });

  /// Makes [userId] an admin with everyday rights, or takes the rights away.
  Future<void> setAdmin(int chatId, int userId, {required bool admin});

  /// The rights an administrator currently has.
  Future<AdminRights> adminRights(int chatId, int userId);

  /// Changes what an administrator may do (keeps them an admin).
  Future<void> setAdminRights(int chatId, int userId, AdminRights rights);

  /// Sends a location pin (not live).
  Future<ChatMessage> sendLocation(
    int chatId,
    double latitude,
    double longitude,
  );

  /// Sends a voice note recorded to [path] (Ogg Opus, [seconds] long).
  Future<ChatMessage> sendVoiceNote(int chatId, String path, int seconds);

  /// Creates a folder holding [chatIds]; renames or deletes one; puts a chat
  /// into a folder or takes it out.
  Future<void> createFolder(String title, List<int> chatIds);
  Future<void> renameFolder(int folderId, String title);
  Future<void> deleteFolder(int folderId);
  Future<void> setChatInFolder(
    int folderId,
    int chatId, {
    required bool included,
  });

  /// Default permissions of the members of a group.
  Future<MemberPermissions> memberPermissions(int chatId);
  Future<void> setMemberPermissions(int chatId, MemberPermissions permissions);

  /// Low-data mode: stop automatic media downloads on mobile data.
  Future<void> setLowData(bool on);

  /// Deletes phone-book contacts that were uploaded to Telegram.
  Future<void> clearImportedContacts();

  /// Live location: [seconds] is how long it stays live (60 to 86400).
  Future<ChatMessage> sendLiveLocation(
    int chatId,
    double lat,
    double lng,
    int seconds,
  );
  Future<void> updateLiveLocation(
    int chatId,
    int messageId,
    double lat,
    double lng,
  );
  Future<void> stopLiveLocation(int chatId, int messageId);

  /// Installed sticker sets, the stickers of one, and sending one.
  Future<List<StickerSetInfo>> stickerSets();
  Future<List<StickerItem>> stickersOf(int setId);
  Future<ChatMessage> sendSticker(int chatId, StickerItem sticker);

  /// The user's saved GIFs and sending one.
  Future<List<GifItem>> savedGifs();
  Future<ChatMessage> sendGif(int chatId, GifItem gif);

  /// Sends a photo that disappears after viewing: [seconds] 0 = view once,
  /// otherwise 1-60 seconds. Telegram allows this in one-to-one chats only.
  Future<ChatMessage> sendDisappearingPhoto(
    int chatId,
    String path,
    int seconds,
  );

  /// The command menu of the bot in a private chat; empty for people and
  /// for chats that are not with a bot.
  Future<List<BotCommand>> botCommands(int chatId);

  /// Stops listening to Telegram updates.
  /// Adds a person to the user's Telegram contacts with the given name.
  Future<void> addContact(int userId, String firstName, String lastName);

  Future<void> removeContact(int userId);

  /// Sends a person's contact card to another chat.
  Future<ChatMessage> shareContact(int toChatId, int userId);

  /// Removes the chat from the list (leaving a group or channel first).
  Future<void> deleteChat(int chatId);

  /// Creates a group with the given people; `null` when Telegram refused.
  Future<ChatSummary?> createGroup(String title, List<int> userIds);

  Future<ChatSummary?> createChannel(String title, String description);

  /// Joins through an invite link (`t.me/+...` or `t.me/joinchat/...`).
  Future<ChatSummary?> joinByLink(String link);

  /// Looks up the chat behind a t.me link without joining it. `null` when the
  /// link is dead.
  Future<LinkChatInfo?> inspectLink(TelegramLink link);

  /// Joins the chat behind [link]. When the chat needs approval a join request
  /// is sent instead and `(requested, null)` is returned.
  Future<(JoinOutcome, ChatSummary?)> joinFromLink(TelegramLink link);

  Future<void> addMembers(int chatId, List<int> userIds);

  /// Looks up a bot by its @username; `null` when it is not a bot.
  Future<({int userId, String name})?> findBot(String username);

  /// Whether the group is a forum (has topics).
  Future<bool> isForum(int chatId);

  /// The topics of a forum group.
  Future<List<ForumTopic>> forumTopics(int chatId);

  /// Chats that have stories right now.
  Future<List<StoryChat>> activeStories();

  /// The stories of one chat, oldest first.
  Future<List<StoryItem>> stories(int chatId);

  /// Whether this account may post stories right now.
  Future<bool> canPostStory();

  /// Posts a photo or video story to your own profile. [periodSeconds] is how
  /// long it stays up (6, 12, 24 or 48 hours).
  Future<void> postStory({
    required String path,
    required String caption,
    required StoryAudience audience,
    required int periodSeconds,
    required bool keepOnProfile,
    String linkUrl = '',
  });

  /// Tells the poster the story was seen (skipped in ghost mode).
  Future<void> markStorySeen(int chatId, int storyId);

  /// Deletes a story the account may delete.
  Future<void> deleteStory(int chatId, int storyId);

  /// Reacts to a story; a null [emoji] removes the reaction.
  Future<void> reactToStory(int chatId, int storyId, String? emoji);

  /// Sends a private reply to a story.
  Future<void> replyToStory(int chatId, int storyId, String text);

  /// Who saw one of your stories.
  Future<List<StoryViewer>> storyViewers(int chatId, int storyId);

  /// Keeps a story on the profile (or takes it off).
  Future<void> pinStory(int chatId, int storyId, {required bool pinned});

  /// Moves a poster's stories to the hidden list (or back to the main bar).
  Future<void> hideStories(int chatId, {required bool hidden});

  /// Sends the account's own phone number to a bot (a mini app asked for it).
  Future<bool> shareMyPhone(int botUserId);

  /// Lets a bot write to this account (a mini app asked for it).
  Future<bool> allowBotWrite(int botUserId);

  /// Installs the sticker sets with these short names; returns how many.
  Future<int> restoreStickerSets(List<String> names);

  /// Text of a voice message, or null when Telegram could not provide it
  /// (speech recognition needs Telegram Premium).
  Future<String?> transcribe(ChatMessage message);

  /// A link that opens the bot's mini app, or null if it has none.
  Future<String?> miniAppUrl(int chatId);

  /// Starts a mini app of [botUserId] in [chatId] (from its menu button or an
  /// inline button). The [WebAppSession] must be closed with [closeWebApp].
  /// [themeParams] is Telegram's `themeParameters` (colours as 0xRRGGBB).
  Future<WebAppSession?> openWebApp(
    int chatId,
    int botUserId,
    String url,
    String title,
    Map<String, int> themeParams,
  );

  Future<void> closeWebApp(int launchId);

  /// The invoice of a bot message ("Pay" button), or null if it cannot be read.
  Future<PaymentOffer?> paymentOffer(ChatMessage message);

  /// Pays a Stars invoice; true when Telegram confirms the payment.
  Future<bool> payWithStars(ChatMessage message, PaymentOffer offer);

  /// The invoice behind a `t.me/$slug` link (a mini app's `openInvoice`).
  Future<PaymentOffer?> paymentOfferBySlug(String slug);

  Future<bool> payWithStarsBySlug(String slug, PaymentOffer offer);

  /// Sends a message a bot prepared (a mini app's "share message") to [chatId].
  Future<bool> sendPreparedMessage(
    int botUserId,
    String preparedId,
    int chatId,
  );

  /// Lets a bot manage the account's emoji status.
  Future<bool> setEmojiStatusAccess(int botUserId, {required bool allowed});

  /// Sets the account's emoji status; null on success, else an error code.
  Future<String?> setEmojiStatus(String customEmojiId, int durationSeconds);

  /// The reply keyboard a bot has put up in this chat, if any.
  Future<ReplyKeyboard?> replyKeyboard(int chatId);

  /// Result of a keyboard-button mini app (`web_app_data_send`).
  Future<void> sendWebAppData(int botUserId, String buttonText, String data);

  /// Public @username of a user, without the @.
  Future<String?> usernameOf(int userId);

  /// Asks an inline bot (`@bot query`) for results to send into [chatId].
  Future<InlineAnswers?> inlineQuery(int chatId, int botUserId, String query);

  /// Sends one of the results of [inlineQuery] into the chat.
  Future<void> sendInlineResult(int chatId, String queryId, String resultId);

  /// Presses a callback button; the bot may answer with a message, an alert or a link.
  Future<BotAnswer?> pressBotButton(ChatMessage message, BotButton button);

  Future<void> dispose();
}
