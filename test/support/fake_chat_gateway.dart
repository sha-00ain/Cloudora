import 'dart:async';

import 'package:cloudora/domain/chat/chat_gateway.dart';
import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/domain/chat/telegram_link.dart';
import 'package:cloudora/domain/preview/media_streamer.dart';
import 'package:cloudora/domain/preview/share_source.dart';

ChatSummary summary(
  int id, {
  String title = 'Chat',
  int order = 1,
  int unread = 0,
  bool pinned = false,
  bool muted = false,
  bool canSend = true,
  String draft = '',
  int autoDeleteSeconds = 0,
  bool markedUnread = false,
  bool secret = false,
  int? userId,
}) => ChatSummary(
  id: id,
  title: title,
  kind: ChatKind.person,
  lastKind: MessageKind.text,
  lastText: 'hi',
  lastDate: DateTime(2026, 1, 1),
  unread: unread,
  muted: muted,
  pinned: pinned,
  order: order,
  avatarFileId: null,
  canSend: canSend,
  draft: draft,
  autoDeleteSeconds: autoDeleteSeconds,
  markedUnread: markedUnread,
  secret: secret,
  userId: userId,
);

ChatMessage message(
  int id, {
  int chatId = 1,
  bool outgoing = false,
  String text = 'hello',
  int day = 1,
}) => ChatMessage(
  id: id,
  chatId: chatId,
  senderName: 'Ann',
  outgoing: outgoing,
  date: DateTime(2026, 1, day, 12, id),
  kind: MessageKind.text,
  text: text,
);

/// In-memory [ChatGateway] that records calls.
class FakeChatGateway implements ChatGateway {
  final controller = StreamController<ChatEvent>.broadcast();
  List<ChatSummary> chats = [];
  List<ChatMessage> pages = []; // newest first
  bool failHistory = false;
  bool failSend = false;
  final read = <int>[];
  final deleted = <int>[];
  final sent = <String>[];
  final sentReplyTo = <int?>[];
  var opened = 0;
  var closed = 0;
  var nextId = 1000;

  @override
  Stream<ChatEvent> get events => controller.stream;

  @override
  List<ChatFolder> folders = [];
  final folderChats = <int, List<ChatSummary>>{};
  final folderLoads = <int>[];

  @override
  Future<List<ChatSummary>> loadFolderChats(int folderId) async {
    folderLoads.add(folderId);
    return [...?folderChats[folderId]];
  }

  @override
  Future<List<ChatSummary>> loadChats() async => chats;

  List<ContactSummary> contactList = [];

  @override
  Future<List<ContactSummary>> contacts() async => contactList;

  @override
  Future<ChatSummary?> openPrivateChat(int userId) async =>
      summary(userId, title: 'User $userId');

  @override
  Future<void> open(int chatId) async => opened++;

  @override
  Future<void> close(int chatId) async => closed++;

  @override
  Future<List<ChatMessage>> history(
    int chatId, {
    int beforeMessageId = 0,
    int limit = 40,
    int topicId = 0,
  }) async {
    historyTopics.add(topicId);
    if (failHistory) throw StateError('offline');
    final older = beforeMessageId == 0
        ? pages
        : pages.where((m) => m.id < beforeMessageId).toList();
    return older.take(limit).toList();
  }

  @override
  Future<ChatMessage> sendText(
    int chatId,
    String text, {
    int? replyTo,
    bool noLinkPreview = false,
  }) async {
    if (failSend) throw StateError('no');
    sent.add(text);
    sentReplyTo.add(replyTo);
    if (noLinkPreview) sentWithoutPreview.add(text);
    return message(nextId++, chatId: chatId, outgoing: true, text: text);
  }

  @override
  Future<ChatMessage> sendFile(
    int chatId,
    String path, {
    String caption = '',
    int? replyTo,
  }) async {
    if (failSend) throw StateError('no');
    sent.add(path);
    return message(nextId++, chatId: chatId, outgoing: true, text: path);
  }

  var failEdit = false;
  final edited = <String>[];

  @override
  Future<ChatMessage> editText(int chatId, int messageId, String text) async {
    if (failEdit) throw StateError('no');
    edited.add(text);
    return message(messageId, chatId: chatId, outgoing: true, text: text);
  }

  @override
  Future<List<ChatMessage>> search(
    int chatId,
    String query, {
    int limit = 50,
    MessageFilter filter = MessageFilter.all,
  }) async {
    searchFilters.add(filter);
    return [
      for (final m in pages)
        if (m.text.contains(query)) m,
    ];
  }

  final searchFilters = <MessageFilter>[];

  final forwarded = <(int, List<int>, int)>[];
  final forwardedAsCopy = <int>[];
  final sentWithoutPreview = <String>[];
  final pinnedMessages = <(int, int, bool)>[];
  final reactionCalls = <(int, int, String, bool)>[];
  final archiveCalls = <(int, bool)>[];
  final unreadCalls = <(int, bool)>[];
  final clearCalls = <(int, bool)>[];
  final drafts = <int, String>{};
  final autoDeleteCalls = <(int, Duration?)>[];
  List<ChatSummary> archived = [];

  @override
  Future<void> forward(
    int from,
    List<int> ids,
    int to, {
    bool asCopy = false,
  }) async {
    if (failAction) throw StateError('no');
    forwarded.add((from, ids, to));
    if (asCopy) forwardedAsCopy.add(to);
  }

  /// The chat's pinned message for the bar under the header.
  ChatMessage? pinnedValue;

  @override
  Future<ChatMessage?> pinnedMessage(int chatId) async => pinnedValue;

  @override
  Future<void> setMessagePinned(int chatId, int id, bool pinned) async {
    if (failAction) throw StateError('no');
    pinnedMessages.add((chatId, id, pinned));
  }

  @override
  Future<void> react(
    int chatId,
    int id,
    String emoji, {
    required bool add,
  }) async {
    if (failAction) throw StateError('no');
    reactionCalls.add((chatId, id, emoji, add));
  }

  @override
  Future<void> setArchived(int chatId, bool archived) async {
    if (failAction) throw StateError('no');
    archiveCalls.add((chatId, archived));
  }

  @override
  Future<List<ChatSummary>> archivedChats() async => archived;

  @override
  Future<void> markUnread(int chatId, bool unread) async {
    if (failAction) throw StateError('no');
    unreadCalls.add((chatId, unread));
  }

  @override
  Future<void> clearHistory(int chatId, {bool forEveryone = false}) async {
    if (failAction) throw StateError('no');
    clearCalls.add((chatId, forEveryone));
  }

  @override
  Future<void> setDraft(int chatId, String text) async {
    if (failAction) throw StateError('no');
    drafts[chatId] = text;
  }

  @override
  Future<void> setAutoDelete(int chatId, Duration? after) async {
    if (failAction) throw StateError('no');
    autoDeleteCalls.add((chatId, after));
  }

  @override
  Future<void> markRead(int chatId, List<int> ids) async => read.addAll(ids);

  final deletedMessages = <(int, List<int>, bool)>[];

  @override
  Future<void> deleteMessages(
    int chatId,
    List<int> ids, {
    required bool revoke,
  }) async {
    _x();
    deletedMessages.add((chatId, ids, revoke));
  }

  @override
  Future<void> deleteOwn(int chatId, List<int> ids) async =>
      deleted.addAll(ids);

  final muteCalls = <(int, Duration?)>[];
  final pinCalls = <(int, bool)>[];
  var failAction = false;

  @override
  Future<void> setMuted(int chatId, Duration? muteFor) async {
    if (failAction) throw StateError('no');
    muteCalls.add((chatId, muteFor));
  }

  @override
  Future<void> setPinned(int chatId, bool pinned) async {
    if (failAction) throw StateError('no');
    pinCalls.add((chatId, pinned));
  }

  final scheduledBy = <int, List<ScheduledMessage>>{};
  var failSchedule = false;

  @override
  Future<ScheduledMessage> scheduleText(
    int chatId,
    String text,
    DateTime sendAt, {
    int? replyTo,
  }) async {
    if (failSchedule) throw StateError('no');
    final m = ScheduledMessage(
      id: nextId++,
      chatId: chatId,
      kind: MessageKind.text,
      text: text,
      sendAt: sendAt,
    );
    scheduledBy.putIfAbsent(chatId, () => []).add(m);
    return m;
  }

  @override
  Future<List<ScheduledMessage>> scheduled(int chatId) async {
    if (failSchedule) throw StateError('no');
    return [...?scheduledBy[chatId]]
      ..sort((a, b) => a.sendAt.compareTo(b.sendAt));
  }

  @override
  Future<void> deleteScheduled(int chatId, List<int> ids) async {
    if (failSchedule) throw StateError('no');
    scheduledBy[chatId]?.removeWhere((m) => ids.contains(m.id));
  }

  // ---- Phases 26-31
  var failExtra = false;
  final translateCalls = <(String, String)>[];
  int? savedId = 777;
  final scopes = <NotifyScope, bool>{};
  final polls = <(int, String, List<String>, bool, bool)>[];
  final contactsSent = <(int, String, String, String)>[];
  ChatDetails detailsValue = const ChatDetails(
    title: 'Group',
    description: 'About',
    memberCount: 2,
    rights: MyChatRights(),
  );
  List<ChatMember> memberList = const [];
  final leaveCalls = <int>[];
  final titles = <int, String>{};
  final descriptions = <int, String>{};
  final removeCalls = <(int, int, bool)>[];
  final unbanCalls = <(int, int)>[];
  final slowCalls = <(int, int)>[];
  final secretCalls = <int>[];

  void _x() {
    if (failExtra) throw StateError('no');
  }

  @override
  Future<String> translate(String text, String languageCode) async {
    _x();
    translateCalls.add((text, languageCode));
    return '[$languageCode] $text';
  }

  @override
  Future<int?> savedMessagesId() async {
    _x();
    return savedId;
  }

  @override
  Future<bool> scopeMuted(NotifyScope scope) async {
    _x();
    return scopes[scope] ?? false;
  }

  @override
  Future<void> setScopeMuted(NotifyScope scope, bool muted) async {
    _x();
    scopes[scope] = muted;
  }

  @override
  Future<ChatMessage> sendPoll(
    int chatId,
    String question,
    List<String> options, {
    bool anonymous = true,
    bool multiple = false,
  }) async {
    _x();
    polls.add((chatId, question, options, anonymous, multiple));
    return message(nextId++, chatId: chatId, outgoing: true, text: question);
  }

  @override
  Future<ChatMessage> sendContact(
    int chatId, {
    required String phone,
    required String firstName,
    String lastName = '',
  }) async {
    _x();
    contactsSent.add((chatId, phone, firstName, lastName));
    return message(nextId++, chatId: chatId, outgoing: true, text: firstName);
  }

  /// What [openStream] returns; `null` means "streaming unavailable".
  MediaStream? streamValue;
  final streamed = <int>[];
  final progress = <int, FileProgress>{};
  final started = <int>[];
  final cancelled = <int>[];

  String? linkValue;

  @override
  Future<String?> messageLink(int chatId, int messageId) async => linkValue;

  @override
  Future<ShareSource?> openShare(ChatAttachment a) async => null;

  @override
  Future<MediaStream?> openStream(ChatAttachment a) async {
    streamed.add(a.fileId);
    return streamValue;
  }

  @override
  Future<FileProgress> fileProgress(int fileId) async =>
      progress[fileId] ??
      const FileProgress(downloaded: 0, total: 100, done: false);

  @override
  Future<void> startDownload(int fileId) async {
    _x();
    started.add(fileId);
  }

  @override
  Future<void> cancelDownload(int fileId) async {
    cancelled.add(fileId);
  }

  ContactProfile contactValue = const ContactProfile(
    userId: 5,
    name: 'Ann Lee',
  );
  final blockedCalls = <(int, bool)>[];

  /// What the chat header's status line shows (`null`: nothing).
  ChatStatus? statusValue;

  int typingCalls = 0;

  @override
  Future<void> setTyping(int chatId) async => typingCalls++;

  @override
  Future<ChatStatus?> chatStatus(ChatSummary chat) async => statusValue;

  @override
  Future<ContactProfile> contactProfile(int chatId) async {
    _x();
    return contactValue;
  }

  @override
  Future<void> setBlocked(int userId, {required bool blocked}) async {
    _x();
    blockedCalls.add((userId, blocked));
    contactValue = ContactProfile(
      userId: contactValue.userId,
      name: contactValue.name,
      username: contactValue.username,
      phone: contactValue.phone,
      bio: contactValue.bio,
      presence: contactValue.presence,
      lastSeen: contactValue.lastSeen,
      isBot: contactValue.isBot,
      isContact: contactValue.isContact,
      blocked: blocked,
    );
  }

  @override
  Future<ChatDetails> details(int chatId) async {
    _x();
    return detailsValue;
  }

  @override
  Future<List<ChatMember>> members(
    int chatId, {
    String query = '',
    int limit = 200,
  }) async {
    _x();
    return [
      for (final m in memberList)
        if (query.isEmpty || m.name.toLowerCase().contains(query.toLowerCase()))
          m,
    ];
  }

  @override
  Future<void> leave(int chatId) async {
    _x();
    leaveCalls.add(chatId);
  }

  @override
  Future<void> setTitle(int chatId, String title) async {
    _x();
    titles[chatId] = title;
  }

  @override
  Future<void> setDescription(int chatId, String description) async {
    _x();
    descriptions[chatId] = description;
  }

  @override
  Future<void> removeMember(int chatId, int userId, {bool ban = false}) async {
    _x();
    removeCalls.add((chatId, userId, ban));
  }

  @override
  Future<void> unbanMember(int chatId, int userId) async {
    _x();
    unbanCalls.add((chatId, userId));
  }

  final protectedCalls = <(int, bool)>[];

  ({ChatSummary chat, ForumTopic topic})? comments;

  @override
  Future<({ChatSummary chat, ForumTopic topic})?> commentThread(
    int chatId,
    int messageId,
  ) async => comments;

  bool storiesAllowed = false;
  final postedLinks = <String>[];
  final deletedStories = <int>[];
  final storyReactions = <(int, String?)>[];
  final storyReplies = <(int, String)>[];
  final pinnedStories = <(int, bool)>[];
  final hiddenStories = <(int, bool)>[];
  var storyViewerList = <StoryViewer>[];
  var phoneShared = false;
  var botWriteAllowed = false;
  final phoneRequests = <int>[];

  @override
  Future<void> deleteStory(int chatId, int storyId) async =>
      deletedStories.add(storyId);

  @override
  Future<void> reactToStory(int chatId, int storyId, String? emoji) async =>
      storyReactions.add((storyId, emoji));

  @override
  Future<void> replyToStory(int chatId, int storyId, String text) async =>
      storyReplies.add((storyId, text));

  @override
  Future<List<StoryViewer>> storyViewers(int chatId, int storyId) async =>
      storyViewerList;

  @override
  Future<void> pinStory(
    int chatId,
    int storyId, {
    required bool pinned,
  }) async => pinnedStories.add((storyId, pinned));

  @override
  Future<void> hideStories(int chatId, {required bool hidden}) async =>
      hiddenStories.add((chatId, hidden));

  PaymentOffer? slugOffer;
  final slugPaid = <String>[];
  final preparedSent = <(int, String, int)>[];
  var preparedOk = true;
  final emojiAccess = <(int, bool)>[];
  final emojiSet = <(String, int)>[];
  String? emojiError;
  ReplyKeyboard? keyboard;
  final webAppData = <(int, String, String)>[];
  final usernames = <int, String>{};

  @override
  Future<PaymentOffer?> paymentOfferBySlug(String slug) async => slugOffer;

  @override
  Future<bool> payWithStarsBySlug(String slug, PaymentOffer offer) async {
    slugPaid.add(slug);
    return true;
  }

  @override
  Future<bool> sendPreparedMessage(
    int botUserId,
    String preparedId,
    int chatId,
  ) async {
    preparedSent.add((botUserId, preparedId, chatId));
    return preparedOk;
  }

  @override
  Future<bool> setEmojiStatusAccess(
    int botUserId, {
    required bool allowed,
  }) async {
    emojiAccess.add((botUserId, allowed));
    return true;
  }

  @override
  Future<String?> setEmojiStatus(
    String customEmojiId,
    int durationSeconds,
  ) async {
    emojiSet.add((customEmojiId, durationSeconds));
    return emojiError;
  }

  @override
  Future<ReplyKeyboard?> replyKeyboard(int chatId) async => keyboard;

  @override
  Future<void> sendWebAppData(
    int botUserId,
    String buttonText,
    String data,
  ) async => webAppData.add((botUserId, buttonText, data));

  @override
  Future<String?> usernameOf(int userId) async => usernames[userId];

  @override
  Future<bool> shareMyPhone(int botUserId) async {
    phoneRequests.add(botUserId);
    return phoneShared;
  }

  @override
  Future<bool> allowBotWrite(int botUserId) async => botWriteAllowed;

  final postedStories =
      <
        ({
          String path,
          String caption,
          StoryAudience audience,
          int period,
          bool keep,
        })
      >[];

  @override
  Future<bool> canPostStory() async => storiesAllowed;

  @override
  Future<void> postStory({
    required String path,
    required String caption,
    required StoryAudience audience,
    required int periodSeconds,
    required bool keepOnProfile,
    String linkUrl = '',
  }) async {
    _x();
    postedLinks.add(linkUrl);
    postedStories.add((
      path: path,
      caption: caption,
      audience: audience,
      period: periodSeconds,
      keep: keepOnProfile,
    ));
  }

  final statRows = <StatRow>[];

  @override
  Future<List<StatRow>> chatStatistics(int chatId) async {
    _x();
    return List.of(statRows);
  }

  final joinRequestList = <JoinRequest>[];
  final processedJoin = <(int, bool)>[];

  @override
  Future<List<JoinRequest>> joinRequests(int chatId) async {
    _x();
    return List.of(joinRequestList);
  }

  @override
  Future<void> processJoinRequest(
    int chatId,
    int userId, {
    required bool approve,
  }) async {
    _x();
    processedJoin.add((userId, approve));
    joinRequestList.removeWhere((r) => r.userId == userId);
  }

  @override
  Future<void> setProtectedContent(int chatId, bool on) async {
    _x();
    protectedCalls.add((chatId, on));
  }

  @override
  Future<void> setSlowMode(int chatId, int seconds) async {
    _x();
    slowCalls.add((chatId, seconds));
  }

  @override
  Future<String> createInviteLink(int chatId) async {
    _x();
    return 'https://t.me/+example$chatId';
  }

  @override
  Future<ChatSummary?> createSecretChat(int userId) async {
    _x();
    secretCalls.add(userId);
    return summary(900 + userId, title: 'Secret', secret: true);
  }

  List<ReportStep> reportSteps = const [ReportStep.done()];
  final reportCalls = <(int, String, List<int>, String)>[];
  final adminCalls = <(int, int, bool)>[];
  final locations = <(int, double, double)>[];
  final voiceNotes = <(int, String, int)>[];

  @override
  Future<ReportStep> report(
    int chatId, {
    String optionId = '',
    List<int> messageIds = const [],
    String text = '',
  }) async {
    _x();
    reportCalls.add((chatId, optionId, messageIds, text));
    final i = reportCalls.length - 1;
    return reportSteps[i < reportSteps.length ? i : reportSteps.length - 1];
  }

  @override
  Future<void> setAdmin(int chatId, int userId, {required bool admin}) async {
    _x();
    adminCalls.add((chatId, userId, admin));
  }

  AdminRights adminRightsValue = const AdminRights();
  final adminRightsSaved = <(int, int, AdminRights)>[];

  @override
  Future<AdminRights> adminRights(int chatId, int userId) async {
    _x();
    return adminRightsValue;
  }

  @override
  Future<void> setAdminRights(
    int chatId,
    int userId,
    AdminRights rights,
  ) async {
    _x();
    adminRightsSaved.add((chatId, userId, rights));
  }

  @override
  Future<ChatMessage> sendLocation(
    int chatId,
    double latitude,
    double longitude,
  ) async {
    _x();
    locations.add((chatId, latitude, longitude));
    return message(nextId++, chatId: chatId, outgoing: true, text: '📍');
  }

  @override
  Future<ChatMessage> sendVoiceNote(
    int chatId,
    String path,
    int seconds,
  ) async {
    _x();
    voiceNotes.add((chatId, path, seconds));
    return message(nextId++, chatId: chatId, outgoing: true, text: '');
  }

  List<StickerSetInfo> sets = const [];
  Map<int, List<StickerItem>> stickersBySet = {};
  List<GifItem> gifs = const [];
  final stickersSent = <(int, int)>[];
  final gifsSent = <(int, int)>[];
  final disappearing = <(int, String, int)>[];

  @override
  Future<List<StickerSetInfo>> stickerSets() async {
    _x();
    return sets;
  }

  @override
  Future<List<StickerItem>> stickersOf(int setId) async {
    _x();
    return stickersBySet[setId] ?? const [];
  }

  @override
  Future<ChatMessage> sendSticker(int chatId, StickerItem sticker) async {
    _x();
    stickersSent.add((chatId, sticker.fileId));
    return message(
      nextId++,
      chatId: chatId,
      outgoing: true,
      text: sticker.emoji,
    );
  }

  @override
  Future<List<GifItem>> savedGifs() async {
    _x();
    return gifs;
  }

  @override
  Future<ChatMessage> sendGif(int chatId, GifItem gif) async {
    _x();
    gifsSent.add((chatId, gif.fileId));
    return message(nextId++, chatId: chatId, outgoing: true, text: 'gif');
  }

  @override
  Future<ChatMessage> sendDisappearingPhoto(
    int chatId,
    String path,
    int seconds,
  ) async {
    _x();
    disappearing.add((chatId, path, seconds));
    return message(nextId++, chatId: chatId, outgoing: true, text: 'photo');
  }

  final folderCalls = <String>[];
  MemberPermissions permissionsValue = const MemberPermissions(
    sendMessages: true,
    sendMedia: true,
    sendPolls: true,
    addLinkPreviews: true,
    inviteUsers: true,
    pinMessages: false,
    changeInfo: false,
  );
  final permissionWrites = <MemberPermissions>[];
  final lowDataCalls = <bool>[];
  var clearedContacts = 0;
  final liveCalls = <String>[];

  @override
  Future<void> createFolder(String title, List<int> chatIds) async {
    _x();
    folderCalls.add('create:$title:${chatIds.join(',')}');
  }

  @override
  Future<void> renameFolder(int folderId, String title) async {
    _x();
    folderCalls.add('rename:$folderId:$title');
  }

  @override
  Future<void> deleteFolder(int folderId) async {
    _x();
    folderCalls.add('delete:$folderId');
  }

  @override
  Future<void> setChatInFolder(
    int folderId,
    int chatId, {
    required bool included,
  }) async {
    _x();
    folderCalls.add('chat:$folderId:$chatId:$included');
  }

  @override
  Future<MemberPermissions> memberPermissions(int chatId) async {
    _x();
    return permissionsValue;
  }

  @override
  Future<void> setMemberPermissions(
    int chatId,
    MemberPermissions permissions,
  ) async {
    _x();
    permissionWrites.add(permissions);
    permissionsValue = permissions;
  }

  @override
  Future<void> setLowData(bool on) async {
    _x();
    lowDataCalls.add(on);
  }

  @override
  Future<void> clearImportedContacts() async {
    _x();
    clearedContacts++;
  }

  @override
  Future<ChatMessage> sendLiveLocation(
    int chatId,
    double lat,
    double lng,
    int seconds,
  ) async {
    _x();
    liveCalls.add('send:$chatId:$lat:$lng:$seconds');
    return message(nextId++, chatId: chatId, outgoing: true, text: '📍');
  }

  @override
  Future<void> updateLiveLocation(
    int chatId,
    int messageId,
    double lat,
    double lng,
  ) async {
    _x();
    liveCalls.add('update:$messageId:$lat:$lng');
  }

  @override
  Future<void> stopLiveLocation(int chatId, int messageId) async {
    _x();
    liveCalls.add('stop:$messageId');
  }

  List<BotCommand> botCommandList = const [];

  @override
  Future<List<BotCommand>> botCommands(int chatId) async {
    _x();
    return botCommandList;
  }

  @override
  Future<String?> localPath(int fileId, {bool wait = true}) async =>
      localPaths[fileId];

  final localPaths = <int, String>{};

  final addedContacts = <(int, String, String)>[];
  final removedContacts = <int>[];
  final sharedContacts = <(int, int)>[];
  final deletedChats = <int>[];
  final createdGroups = <(String, List<int>)>[];
  final createdChannels = <(String, String)>[];
  final joinedLinks = <String>[];
  final addedMembers = <(int, List<int>)>[];

  @override
  Future<void> addContact(int userId, String firstName, String lastName) async {
    _x();
    addedContacts.add((userId, firstName, lastName));
  }

  @override
  Future<void> removeContact(int userId) async {
    _x();
    removedContacts.add(userId);
  }

  @override
  Future<ChatMessage> shareContact(int toChatId, int userId) async {
    _x();
    sharedContacts.add((toChatId, userId));
    return message(900, chatId: toChatId, outgoing: true, text: 'contact');
  }

  @override
  Future<void> deleteChat(int chatId) async {
    _x();
    deletedChats.add(chatId);
  }

  @override
  Future<ChatSummary?> createGroup(String title, List<int> userIds) async {
    _x();
    createdGroups.add((title, userIds));
    return summary(77, title: title);
  }

  @override
  Future<ChatSummary?> createChannel(String title, String description) async {
    _x();
    createdChannels.add((title, description));
    return summary(78, title: title);
  }

  @override
  Future<ChatSummary?> joinByLink(String link) async {
    _x();
    joinedLinks.add(link);
    return summary(79, title: 'Joined');
  }

  LinkChatInfo? linkInfo;
  JoinOutcome joinOutcome = JoinOutcome.joined;
  final joinedFromLink = <TelegramLink>[];

  @override
  Future<LinkChatInfo?> inspectLink(TelegramLink link) async {
    _x();
    return linkInfo;
  }

  @override
  Future<(JoinOutcome, ChatSummary?)> joinFromLink(TelegramLink link) async {
    _x();
    joinedFromLink.add(link);
    return (
      joinOutcome,
      joinOutcome == JoinOutcome.joined ? summary(90, title: 'Joined') : null,
    );
  }

  ({int userId, String name})? botFound;

  @override
  Future<({int userId, String name})?> findBot(String username) async =>
      botFound;

  @override
  Future<void> addMembers(int chatId, List<int> userIds) async {
    _x();
    addedMembers.add((chatId, userIds));
  }

  final historyTopics = <int>[];
  bool forum = false;
  List<ForumTopic> topics = [];
  List<StoryChat> storyChats = [];
  List<StoryItem> storyItems = [];
  final seenStories = <(int, int)>[];
  final restoredStickers = <String>[];
  String? transcript;
  String? miniApp;

  @override
  Future<bool> isForum(int chatId) async => forum;

  @override
  Future<List<ForumTopic>> forumTopics(int chatId) async {
    _x();
    return topics;
  }

  @override
  Future<List<StoryChat>> activeStories() async {
    _x();
    return storyChats;
  }

  @override
  Future<List<StoryItem>> stories(int chatId) async {
    _x();
    return [
      for (final s in storyItems)
        if (s.chatId == chatId) s,
    ];
  }

  @override
  Future<void> markStorySeen(int chatId, int storyId) async =>
      seenStories.add((chatId, storyId));

  @override
  Future<int> restoreStickerSets(List<String> names) async {
    _x();
    restoredStickers.addAll(names);
    return names.length;
  }

  @override
  Future<String?> transcribe(ChatMessage message) async => transcript;

  @override
  Future<String?> miniAppUrl(int chatId) async => miniApp;

  PaymentOffer? offer;
  final paid = <String>[];

  @override
  Future<PaymentOffer?> paymentOffer(ChatMessage message) async => offer;

  @override
  Future<bool> payWithStars(ChatMessage message, PaymentOffer o) async {
    paid.add(o.formId);
    return true;
  }

  InlineAnswers? inlineAnswers;
  final sentInline = <(String, String)>[];

  @override
  Future<InlineAnswers?> inlineQuery(
    int chatId,
    int botUserId,
    String query,
  ) async => inlineAnswers;

  @override
  Future<void> sendInlineResult(
    int chatId,
    String queryId,
    String resultId,
  ) async => sentInline.add((queryId, resultId));

  final closedWebApps = <int>[];
  final pressedButtons = <BotButton>[];
  BotAnswer? botAnswer;

  @override
  Future<WebAppSession?> openWebApp(
    int chatId,
    int botUserId,
    String url,
    String title,
    Map<String, int> themeParams,
  ) async => WebAppSession(url: url, launchId: 5, title: title);

  @override
  Future<void> closeWebApp(int launchId) async => closedWebApps.add(launchId);

  @override
  Future<BotAnswer?> pressBotButton(
    ChatMessage message,
    BotButton button,
  ) async {
    pressedButtons.add(button);
    return botAnswer;
  }

  @override
  Future<void> dispose() async => controller.close();
}
