/// Telegram features that sit next to chatting: quick replies, Saved Messages
/// topics, boosts, Stars and gifts, Business settings, live-stream keys.
/// Everything here is a thin layer over Telegram's own server features: when
/// the account or chat is not allowed to use one, Telegram's error comes back
/// as [ExtrasException] and is shown as is.
library;

/// Telegram refused (needs Premium / Business, no admin rights, ...).
class ExtrasException implements Exception {
  const ExtrasException(this.message);
  final String message;
  @override
  String toString() => message;
}

final class QuickReply {
  const QuickReply({
    required this.id,
    required this.name,
    required this.count,
    this.firstText = '',
  });
  final int id;
  final String name;
  final int count;
  final String firstText;
}

final class QuickReplyItem {
  const QuickReplyItem({required this.id, required this.text});
  final int id;
  final String text;
}

enum SavedTopicKind { myNotes, hidden, fromChat }

final class SavedTopic {
  const SavedTopic({
    required this.id,
    required this.kind,
    required this.title,
    required this.pinned,
    required this.lastText,
    required this.date,
    this.chatId = 0,
  });
  final int id;
  final SavedTopicKind kind;

  /// Name of the chat or person the messages were saved from (empty for
  /// [SavedTopicKind.myNotes] / [SavedTopicKind.hidden]; the UI names those).
  final String title;
  final bool pinned;
  final String lastText;
  final DateTime date;
  final int chatId;
}

final class SavedTopicMessage {
  const SavedTopicMessage({
    required this.id,
    required this.text,
    required this.date,
    this.from = '',
  });
  final int id;
  final String text;
  final DateTime date;
  final String from;
}

final class BoostSlot {
  const BoostSlot({
    required this.id,
    required this.boostedChatId,
    this.expires,
    this.cooldownUntil,
  });
  final int id;

  /// 0 when the slot is free.
  final int boostedChatId;
  final DateTime? expires;
  final DateTime? cooldownUntil;
}

final class BoostStatus {
  const BoostStatus({
    required this.level,
    required this.boosts,
    required this.currentLevelBoosts,
    required this.nextLevelBoosts,
    required this.link,
    required this.premiumMembers,
    required this.premiumPercent,
    required this.myBoostSlots,
  });
  final int level;
  final int boosts;
  final int currentLevelBoosts;

  /// 0 at the highest level.
  final int nextLevelBoosts;
  final String link;
  final int premiumMembers;
  final double premiumPercent;

  /// Slot ids of the current user that already boost this chat.
  final List<int> myBoostSlots;
}

final class Booster {
  const Booster({required this.name, required this.count, this.expires});
  final String name;
  final int count;
  final DateTime? expires;
}

final class StarTransactionInfo {
  const StarTransactionInfo({
    required this.id,
    required this.stars,
    required this.date,
    required this.refund,
    this.kind = '',
  });
  final String id;

  /// Negative when Stars were spent.
  final int stars;
  final DateTime date;
  final bool refund;
  final String kind;
}

final class StarsOverview {
  const StarsOverview({
    required this.balance,
    required this.transactions,
    this.nextOffset = '',
  });
  final int balance;
  final List<StarTransactionInfo> transactions;
  final String nextOffset;
}

final class GiftOption {
  const GiftOption({
    required this.id,
    required this.stars,
    required this.emoji,
    required this.limited,
    required this.soldOut,
  });
  final int id;
  final int stars;
  final String emoji;
  final bool limited;
  final bool soldOut;
}

final class ReceivedGiftInfo {
  const ReceivedGiftInfo({
    required this.id,
    required this.from,
    required this.text,
    required this.stars,
    required this.date,
    required this.upgraded,
  });
  final String id;
  final String from;
  final String text;
  final int stars;
  final DateTime date;
  final bool upgraded;
}

/// Opening hours as Telegram stores them: minutes since Monday 00:00.
final class OpenInterval {
  const OpenInterval(this.start, this.end);
  final int start;
  final int end;
}

enum AwaySchedule { always, outsideHours, custom }

/// Who an auto reply goes to.
enum BusinessAudience { everyone, newChats, contacts, nonContacts }

final class BusinessAutoReply {
  const BusinessAutoReply({
    required this.shortcutId,
    required this.audience,
    this.inactivityDays = 7,
    this.schedule = AwaySchedule.always,
    this.offlineOnly = false,
    this.customStart,
    this.customEnd,
  });
  final int shortcutId;
  final BusinessAudience audience;

  /// Greeting only: 7, 14, 21 or 28.
  final int inactivityDays;

  /// Away message only.
  final AwaySchedule schedule;
  final bool offlineOnly;
  final DateTime? customStart;
  final DateTime? customEnd;
}

final class BusinessSettings {
  const BusinessSettings({
    this.timeZoneId = '',
    this.hours = const [],
    this.address = '',
    this.greeting,
    this.away,
    this.chatLinks = const [],
  });
  final String timeZoneId;
  final List<OpenInterval> hours;
  final String address;
  final BusinessAutoReply? greeting;
  final BusinessAutoReply? away;
  final List<({String title, String link, int views})> chatLinks;
}

final class TimeZoneOption {
  const TimeZoneOption(this.id, this.name, this.offsetSeconds);
  final String id;
  final String name;
  final int offsetSeconds;
}

final class RtmpInfo {
  const RtmpInfo({required this.url, required this.key});
  final String url;
  final String key;
}

abstract interface class TelegramExtrasGateway {
  // ---- quick replies
  Future<List<QuickReply>> quickReplies();
  Future<List<QuickReplyItem>> quickReplyMessages(int shortcutId);
  Future<void> createQuickReply(String name, String firstText);
  Future<void> renameQuickReply(int shortcutId, String name);
  Future<void> deleteQuickReply(int shortcutId);
  Future<void> addQuickReplyText(String shortcutName, String text);
  Future<void> deleteQuickReplyMessage(int shortcutId, int messageId);
  Future<void> sendQuickReply(int chatId, int shortcutId);

  // ---- Saved Messages topics
  Future<List<SavedTopic>> savedTopics();
  Future<List<SavedTopicMessage>> savedTopicHistory(
    int topicId, {
    int fromMessageId = 0,
  });
  Future<void> pinSavedTopic(int topicId, bool pinned);
  Future<void> deleteSavedTopic(int topicId);

  // ---- boosts
  Future<BoostStatus> boostStatus(int chatId);
  Future<List<BoostSlot>> boostSlots();
  Future<void> boostChat(int chatId, List<int> slotIds);
  Future<List<Booster>> boosters(int chatId);

  // ---- Stars and gifts
  Future<StarsOverview> stars({String offset = ''});
  Future<List<GiftOption>> gifts();
  Future<void> sendGift(
    int giftId,
    int userId, {
    String text = '',
    bool private = false,
  });
  Future<List<ReceivedGiftInfo>> receivedGifts();

  // ---- Business
  Future<BusinessSettings> business();
  Future<List<TimeZoneOption>> timeZones();
  Future<void> setBusinessHours(String timeZoneId, List<OpenInterval> hours);
  Future<void> setBusinessAddress(String address);
  Future<void> setBusinessGreeting(BusinessAutoReply? greeting);
  Future<void> setBusinessAway(BusinessAutoReply? away);

  // ---- live streams
  Future<RtmpInfo> rtmpInfo(int chatId);
  Future<RtmpInfo> replaceRtmpKey(int chatId);
}

typedef TelegramExtrasFactory = TelegramExtrasGateway Function();
