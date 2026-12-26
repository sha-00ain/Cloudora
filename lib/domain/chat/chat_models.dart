enum ChatKind { person, group, channel, savedMessages }

/// Which kind of chats a notification default applies to.
enum NotifyScope { privateChats, groups, channels }

enum MessageKind { text, photo, video, audio, voice, document, sticker, other }

enum SendState { sent, sending, failed }

/// One row of the chat list.
final class ChatSummary {
  const ChatSummary({
    required this.id,
    required this.title,
    required this.kind,
    required this.lastKind,
    required this.lastText,
    required this.lastDate,
    required this.unread,
    required this.muted,
    required this.pinned,
    required this.order,
    required this.avatarFileId,
    required this.canSend,
    this.draft = '',
    this.autoDeleteSeconds = 0,
    this.markedUnread = false,
    this.secret = false,
    this.userId,
  });

  final int id;
  final String title;

  /// An end-to-end encrypted secret chat (tied to this device).
  final bool secret;

  /// The other person's user id in a private or secret chat.
  final int? userId;
  final ChatKind kind;

  /// Unsent text left in the message box (kept by Telegram, so it follows
  /// the account to other devices).
  final String draft;

  /// Telegram's auto-delete timer for the chat in seconds; 0 = off.
  final int autoDeleteSeconds;

  /// The user marked the chat as unread by hand.
  final bool markedUnread;

  /// What the newest message is (for the "Photo" style label) and its text.
  final MessageKind? lastKind;
  final String lastText;
  final DateTime? lastDate;
  final int unread;
  final bool muted;
  final bool pinned;

  /// Sort key from Telegram (bigger = nearer the top).
  final int order;

  /// Small profile picture file, if any.
  final int? avatarFileId;

  /// False for broadcast channels.
  final bool canSend;
}

/// A file attached to a message.
final class ChatAttachment {
  const ChatAttachment({
    required this.fileId,
    required this.name,
    required this.size,
    required this.mime,
    this.previewFileId,
    this.width = 0,
    this.height = 0,
    this.durationSeconds = 0,
  });

  /// The full file.
  final int fileId;
  final String name;
  final int size;
  final String mime;

  /// A small picture to show in the bubble (photo size or video thumbnail).
  final int? previewFileId;
  final int width;
  final int height;
  final int durationSeconds;
}

/// Kinds of formatting / links inside a message text.
enum EntityKind {
  bold,
  italic,
  underline,
  strike,
  code,
  pre,
  spoiler,
  url,
  textUrl,
  mention,
  hashtag,
  email,
  phone,
  botCommand,
}

/// A formatted part of a text: [offset] and [length] are UTF-16 units, the
/// same as Dart string indexes.
final class TextEntity {
  const TextEntity({
    required this.kind,
    required this.offset,
    required this.length,
    this.url,
  });

  final EntityKind kind;
  final int offset;
  final int length;

  /// Target of a [EntityKind.textUrl].
  final String? url;
}

/// The card Telegram shows under a message that contains a link.
final class LinkPreview {
  const LinkPreview({
    required this.url,
    this.siteName = '',
    this.title = '',
    this.description = '',
  });

  final String url;
  final String siteName;
  final String title;
  final String description;
}

final class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.chatId,
    required this.senderName,
    required this.outgoing,
    required this.date,
    required this.kind,
    required this.text,
    this.attachment,
    this.replyToId,
    this.state = SendState.sent,
    this.reactions = const [],
    this.pinned = false,
    this.entities = const [],
    this.edited = false,
    this.forwardedFrom,
    this.preview,
    this.commentCount = 0,
    this.buttons = const [],
    this.senderUserId,
  });

  /// Inline keyboard under a bot message (rows of buttons).
  final List<List<BotButton>> buttons;

  /// The user that sent it (needed to open a bot's mini app from a button).
  final int? senderUserId;

  /// Comments under a channel post (0 when none or not a post).
  final int commentCount;

  /// The text was edited after sending.
  final bool edited;

  /// Who a forwarded message came from; `null` when it was not forwarded.
  final String? forwardedFrom;

  final LinkPreview? preview;

  /// Formatting and links of [text].
  final List<TextEntity> entities;

  /// Emoji reactions with their counts, most used first.
  final List<MessageReaction> reactions;

  /// Pinned in its chat.
  final bool pinned;

  final int id;
  final int chatId;
  final String senderName;
  final bool outgoing;
  final DateTime date;
  final MessageKind kind;

  /// Message text or the caption of a file.
  final String text;
  final ChatAttachment? attachment;
  final int? replyToId;
  final SendState state;

  ChatMessage withReactions(List<MessageReaction> r) => ChatMessage(
    id: id,
    chatId: chatId,
    senderName: senderName,
    outgoing: outgoing,
    date: date,
    kind: kind,
    text: text,
    attachment: attachment,
    replyToId: replyToId,
    state: state,
    reactions: r,
    pinned: pinned,
    entities: entities,
    edited: edited,
    forwardedFrom: forwardedFrom,
    preview: preview,
  );

  ChatMessage withPinned(bool value) => ChatMessage(
    id: id,
    chatId: chatId,
    senderName: senderName,
    outgoing: outgoing,
    date: date,
    kind: kind,
    text: text,
    attachment: attachment,
    replyToId: replyToId,
    state: state,
    reactions: reactions,
    pinned: value,
    entities: entities,
    edited: edited,
    forwardedFrom: forwardedFrom,
    preview: preview,
  );

  ChatMessage copyWith({int? id, SendState? state, String? text}) =>
      ChatMessage(
        id: id ?? this.id,
        chatId: chatId,
        senderName: senderName,
        outgoing: outgoing,
        date: date,
        kind: kind,
        text: text ?? this.text,
        attachment: attachment,
        replyToId: replyToId,
        state: state ?? this.state,
        reactions: reactions,
        pinned: pinned,
        entities: text == null ? entities : const [],
        edited: edited || text != null,
        forwardedFrom: forwardedFrom,
        preview: text == null ? preview : null,
      );
}

/// Things Telegram shows under a chat's name while they happen.
enum ChatActionKind {
  typing,
  recordingVoice,
  recordingVideo,
  uploading,
  choosingSticker,
}

/// The small line under a chat's name: presence of a person or the member
/// count of a group / channel.
final class ChatStatus {
  const ChatStatus({this.profile, this.memberCount});

  final ContactProfile? profile;
  final int? memberCount;
}

/// One emoji reaction on a message.
final class MessageReaction {
  const MessageReaction({
    required this.emoji,
    required this.count,
    required this.mine,
  });

  final String emoji;
  final int count;

  /// The user chose this reaction.
  final bool mine;
}

/// Which messages a chat search should return.
enum MessageFilter { all, photos, videos, files, audio, links }

/// The emoji offered in the quick reaction row.
const quickReactions = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

/// A person from the user's Telegram contacts.
final class ContactSummary {
  const ContactSummary({
    required this.userId,
    required this.name,
    this.username,
    this.phone,
    this.avatarFileId,
  });

  final int userId;
  final String name;
  final String? username;
  final String? phone;
  final int? avatarFileId;
}

/// One of the user's Telegram chat folders ("Work", "Family"...).
final class ChatFolder {
  const ChatFolder({required this.id, required this.title});

  final int id;
  final String title;
}

/// A message waiting to be sent at a later time (Telegram "scheduled message").
final class ScheduledMessage {
  const ScheduledMessage({
    required this.id,
    required this.chatId,
    required this.kind,
    required this.text,
    required this.sendAt,
  });

  final int id;
  final int chatId;
  final MessageKind kind;

  /// Text or caption; empty for media without a caption.
  final String text;
  final DateTime sendAt;
}

/// One member of a group or channel.
final class ChatMember {
  const ChatMember({
    required this.userId,
    required this.name,
    required this.role,
    this.avatarFileId,
    this.username,
  });

  final int userId;
  final String name;
  final MemberRole role;
  final int? avatarFileId;

  /// Public @username, when the person has one.
  final String? username;
}

enum MemberRole { owner, admin, member, restricted }

/// What the user may do in a group or channel.
final class MyChatRights {
  const MyChatRights({
    this.isMember = true,
    this.isAdmin = false,
    this.canEditInfo = false,
    this.canRestrict = false,
    this.canInvite = false,
    this.canPromote = false,
  });

  final bool isMember;
  final bool isAdmin;
  final bool canEditInfo;
  final bool canRestrict;
  final bool canInvite;
  final bool canPromote;
}

/// Group or channel details shown on the info page.
final class ChatDetails {
  const ChatDetails({
    required this.title,
    required this.description,
    required this.memberCount,
    required this.rights,
    this.slowModeSeconds = 0,
    this.protectedContent = false,
    this.canToggleProtected = false,
  });

  final String title;
  final String description;
  final int memberCount;
  final MyChatRights rights;
  final int slowModeSeconds;

  /// Members may not forward or save messages (set by the owner).
  final bool protectedContent;

  /// Only the owner can switch [protectedContent].
  final bool canToggleProtected;
}

/// One command a bot offers ("/start", "/help"...).
final class BotCommand {
  const BotCommand({required this.command, required this.description});

  /// Without the leading slash.
  final String command;
  final String description;
}

/// One thing the user can pick when reporting a chat.
final class ReportOption {
  const ReportOption({required this.id, required this.text});

  /// Opaque id from Telegram (base64), sent back unchanged.
  final String id;
  final String text;
}

enum ReportStepKind { done, options, textRequired, messagesRequired }

/// Telegram guides a report through several steps; this is one of them.
final class ReportStep {
  const ReportStep.done() : this._(ReportStepKind.done);
  const ReportStep.messagesRequired() : this._(ReportStepKind.messagesRequired);
  const ReportStep.options(String title, List<ReportOption> options)
    : this._(ReportStepKind.options, title: title, options: options);
  const ReportStep.textRequired(String optionId, {bool optional = false})
    : this._(
        ReportStepKind.textRequired,
        optionId: optionId,
        optional: optional,
      );

  const ReportStep._(
    this.kind, {
    this.title = '',
    this.options = const [],
    this.optionId = '',
    this.optional = false,
  });

  final ReportStepKind kind;
  final String title;
  final List<ReportOption> options;
  final String optionId;
  final bool optional;
}

/// What Telegram knows about the chat a link points to.
final class LinkChatInfo {
  const LinkChatInfo({
    required this.title,
    this.chat,
    this.description = '',
    this.memberCount = 0,
    this.isChannel = false,
    this.needsRequest = false,
    this.isMember = false,
    this.isPublic = false,
  });

  final String title;

  /// The chat itself when the account already has it (member, or a user /
  /// public chat that can be opened).
  final ChatSummary? chat;
  final String description;
  final int memberCount;
  final bool isChannel;

  /// Joining needs an admin's approval (a request is sent).
  final bool needsRequest;
  final bool isMember;
  final bool isPublic;
}

/// What happened when joining from a link.
enum JoinOutcome { joined, requested }

/// What one administrator may do (Telegram's "admin rights" switches).
final class AdminRights {
  const AdminRights({
    this.changeInfo = true,
    this.deleteMessages = true,
    this.inviteUsers = true,
    this.restrictMembers = true,
    this.pinMessages = true,
    this.manageVideoChats = false,
    this.promoteMembers = false,
    this.anonymous = false,
    this.title = '',
  });

  final bool changeInfo;
  final bool deleteMessages;
  final bool inviteUsers;
  final bool restrictMembers;
  final bool pinMessages;
  final bool manageVideoChats;
  final bool promoteMembers;
  final bool anonymous;

  /// The custom title shown next to the admin's name.
  final String title;

  AdminRights copyWith({
    bool? changeInfo,
    bool? deleteMessages,
    bool? inviteUsers,
    bool? restrictMembers,
    bool? pinMessages,
    bool? manageVideoChats,
    bool? promoteMembers,
    bool? anonymous,
    String? title,
  }) => AdminRights(
    changeInfo: changeInfo ?? this.changeInfo,
    deleteMessages: deleteMessages ?? this.deleteMessages,
    inviteUsers: inviteUsers ?? this.inviteUsers,
    restrictMembers: restrictMembers ?? this.restrictMembers,
    pinMessages: pinMessages ?? this.pinMessages,
    manageVideoChats: manageVideoChats ?? this.manageVideoChats,
    promoteMembers: promoteMembers ?? this.promoteMembers,
    anonymous: anonymous ?? this.anonymous,
    title: title ?? this.title,
  );
}

/// What ordinary members may do in a group (Telegram's default permissions).
final class MemberPermissions {
  const MemberPermissions({
    required this.sendMessages,
    required this.sendMedia,
    required this.sendPolls,
    required this.addLinkPreviews,
    required this.inviteUsers,
    required this.pinMessages,
    required this.changeInfo,
  });

  final bool sendMessages;
  final bool sendMedia;
  final bool sendPolls;
  final bool addLinkPreviews;
  final bool inviteUsers;
  final bool pinMessages;
  final bool changeInfo;

  MemberPermissions copyWith({
    bool? sendMessages,
    bool? sendMedia,
    bool? sendPolls,
    bool? addLinkPreviews,
    bool? inviteUsers,
    bool? pinMessages,
    bool? changeInfo,
  }) => MemberPermissions(
    sendMessages: sendMessages ?? this.sendMessages,
    sendMedia: sendMedia ?? this.sendMedia,
    sendPolls: sendPolls ?? this.sendPolls,
    addLinkPreviews: addLinkPreviews ?? this.addLinkPreviews,
    inviteUsers: inviteUsers ?? this.inviteUsers,
    pinMessages: pinMessages ?? this.pinMessages,
    changeInfo: changeInfo ?? this.changeInfo,
  );

  @override
  bool operator ==(Object other) =>
      other is MemberPermissions &&
      other.sendMessages == sendMessages &&
      other.sendMedia == sendMedia &&
      other.sendPolls == sendPolls &&
      other.addLinkPreviews == addLinkPreviews &&
      other.inviteUsers == inviteUsers &&
      other.pinMessages == pinMessages &&
      other.changeInfo == changeInfo;

  @override
  int get hashCode => Object.hash(
    sendMessages,
    sendMedia,
    sendPolls,
    addLinkPreviews,
    inviteUsers,
    pinMessages,
    changeInfo,
  );
}

/// An installed sticker set (only the name and id; its stickers load on demand).
final class StickerSetInfo {
  const StickerSetInfo({required this.id, required this.title, this.name = ''});

  final int id;
  final String title;

  /// Telegram's short name of the set (the `addstickers/<name>` part).
  final String name;
}

/// One topic of a forum group.
final class ForumTopic {
  const ForumTopic({
    required this.id,
    required this.title,
    this.unread = 0,
    this.general = false,
  });

  /// The topic's root message id (what replies and history are keyed by).
  final int id;
  final String title;
  final int unread;
  final bool general;
}

/// A chat (person or channel) that has stories to look at.
final class StoryChat {
  const StoryChat({
    required this.chatId,
    required this.title,
    required this.hasUnseen,
    this.avatarFileId,
  });

  final int chatId;
  final String title;
  final bool hasUnseen;
  final int? avatarFileId;
}

/// One story. Video stories carry [fileId] of the video, photos of the photo.
final class StoryItem {
  const StoryItem({
    required this.id,
    required this.chatId,
    required this.fileId,
    required this.isVideo,
    required this.date,
    this.caption = '',
    this.canDelete = false,
    this.canReply = false,
    this.canSeeViewers = false,
    this.canPin = false,
    this.pinned = false,
    this.viewCount = 0,
    this.myReaction = '',
  });

  final int id;
  final int chatId;
  final int fileId;
  final bool isVideo;
  final DateTime date;
  final String caption;

  /// What the account may do with this story.
  final bool canDelete;
  final bool canReply;
  final bool canSeeViewers;
  final bool canPin;

  /// Kept on the poster's profile after it expires.
  final bool pinned;
  final int viewCount;

  /// The emoji the account reacted with, or ''.
  final String myReaction;
}

/// Someone who saw a story, with their reaction if any.
final class StoryViewer {
  const StoryViewer({
    required this.userId,
    required this.name,
    this.reaction = '',
    this.time,
  });
  final int userId;
  final String name;
  final String reaction;
  final DateTime? time;
}

/// A still (WebP) sticker. Animated and video stickers are not offered.
final class StickerItem {
  const StickerItem({
    required this.fileId,
    required this.emoji,
    this.width = 0,
    this.height = 0,
  });

  final int fileId;
  final String emoji;
  final int width;
  final int height;
}

/// A GIF the user saved in Telegram.
final class GifItem {
  const GifItem({
    required this.fileId,
    this.previewFileId,
    this.durationSeconds = 0,
    this.width = 0,
    this.height = 0,
  });

  final int fileId;
  final int? previewFileId;
  final int durationSeconds;
  final int width;
  final int height;
}

/// How recently a person was online, as Telegram reports it (it hides exact
/// times for people who chose so).
enum PresenceKind {
  online,
  recently,
  lastWeek,
  lastMonth,
  longAgo,
  lastSeen,
  hidden,
}

/// What the contact page of a private chat shows.
final class ContactProfile {
  const ContactProfile({
    required this.userId,
    required this.name,
    this.username,
    this.phone,
    this.bio = '',
    this.presence = PresenceKind.hidden,
    this.lastSeen,
    this.isBot = false,
    this.isContact = false,
    this.blocked = false,
  });

  final int userId;
  final String name;
  final String? username;
  final String? phone;
  final String bio;
  final PresenceKind presence;
  final DateTime? lastSeen;
  final bool isBot;
  final bool isContact;
  final bool blocked;
}

/// How far a file download has come.
final class FileProgress {
  const FileProgress({
    required this.downloaded,
    required this.total,
    required this.done,
    this.path,
  });

  final int downloaded;
  final int total;
  final bool done;

  /// The cached copy once [done].
  final String? path;

  double? get fraction =>
      total <= 0 ? null : (downloaded / total).clamp(0.0, 1.0);
}

/// Someone waiting to be let into a group or channel.
final class JoinRequest {
  const JoinRequest({
    required this.userId,
    required this.name,
    required this.bio,
    required this.date,
  });
  final int userId;
  final String name;
  final String bio;
  final DateTime date;
}

/// One number from a group or channel statistics report.
final class StatRow {
  const StatRow({
    required this.key,
    required this.value,
    required this.previous,
    required this.growth,
  });

  /// Telegram's field name, e.g. `member_count`.
  final String key;
  final double value;
  final double previous;

  /// Percentage change over the period.
  final double growth;
}

/// Who can see a story you post.
enum StoryAudience { everyone, contacts, closeFriends }

enum BotButtonKind { url, callback, webApp, copy, buy, switchInline, other }

/// One button of a bot's inline keyboard.
final class BotButton {
  const BotButton({required this.text, required this.kind, this.data = ''});
  final String text;
  final BotButtonKind kind;

  /// The link ([BotButtonKind.url], [BotButtonKind.webApp]), the text to copy,
  /// or the callback payload (base64) for [BotButtonKind.callback].
  final String data;
}

enum KeyboardButtonKind { text, phone, location, webApp, other }

/// One key of a bot's reply keyboard.
final class KeyboardButton {
  const KeyboardButton({
    required this.text,
    this.kind = KeyboardButtonKind.text,
    this.url = '',
  });
  final String text;
  final KeyboardButtonKind kind;

  /// Mini app address for [KeyboardButtonKind.webApp].
  final String url;
}

/// The keyboard a bot shows instead of the phone keyboard.
final class ReplyKeyboard {
  const ReplyKeyboard({
    required this.rows,
    this.placeholder = '',
    this.oneTime = false,
  });
  final List<List<KeyboardButton>> rows;
  final String placeholder;
  final bool oneTime;
}

/// What a bot answered to a callback button.
final class BotAnswer {
  const BotAnswer({this.text = '', this.alert = false, this.url = ''});
  final String text;
  final bool alert;
  final String url;
}

/// A running mini app: [launchId] must be closed when the page closes.
final class WebAppSession {
  const WebAppSession({
    required this.url,
    required this.launchId,
    required this.title,
  });
  final String url;
  final int launchId;
  final String title;
}

/// One answer to an inline query (`@bot something`).
final class InlineResult {
  const InlineResult({
    required this.id,
    required this.title,
    required this.description,
  });
  final String id;
  final String title;
  final String description;
}

/// The answers of one inline query; [queryId] is needed to send one of them.
final class InlineAnswers {
  const InlineAnswers({required this.queryId, required this.results});
  final String queryId;
  final List<InlineResult> results;
}

/// What a bot's invoice asks you to pay.
final class PaymentOffer {
  const PaymentOffer({
    required this.formId,
    required this.title,
    required this.description,
    required this.currency,
    required this.total,
    required this.isStars,
    this.providerUrl = '',
  });
  final String formId;
  final String title;
  final String description;

  /// ISO currency, or `XTR` for Telegram Stars.
  final String currency;

  /// In the currency's smallest unit (cents), or whole Stars.
  final int total;
  final bool isStars;

  /// A payment page the provider hosts (opened in the in-app browser); empty
  /// for Stars and for providers that need card details Cloudora cannot take.
  final String providerUrl;
}
