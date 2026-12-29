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

/// A pack of Stars that can be bought with a card.
final class StarOption {
  const StarOption({
    required this.stars,
    required this.currency,
    required this.amount,
  });
  final int stars;
  final String currency;

  /// Smallest currency unit (cents).
  final int amount;
}

/// A way to pay for a new giveaway.
final class GiveawayOption {
  const GiveawayOption({
    required this.premium,
    required this.currency,
    required this.amount,
    required this.months,
    required this.stars,
    required this.winnerChoices,
  });

  /// True: Telegram Premium for each winner; false: Stars shared by winners.
  final bool premium;
  final String currency;
  final int amount;
  final int months;
  final int stars;

  /// Allowed winner counts (one value for a Premium option).
  final List<int> winnerChoices;
}

/// A giveaway that was already paid for and can be started.
final class PrepaidGiveaway {
  const PrepaidGiveaway({
    required this.id,
    required this.winners,
    required this.months,
    required this.stars,
    required this.boosts,
  });
  final int id;
  final int winners;

  /// Premium months per winner (0 for a Stars giveaway).
  final int months;

  /// Stars shared by the winners (0 for a Premium giveaway).
  final int stars;
  final int boosts;
}

final class BoostStatus {
  const BoostStatus({
    this.prepaid = const [],
    required this.level,
    required this.boosts,
    required this.currentLevelBoosts,
    required this.nextLevelBoosts,
    required this.link,
    required this.premiumMembers,
    required this.premiumPercent,
    required this.myBoostSlots,
  });
  final List<PrepaidGiveaway> prepaid;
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
    this.canUpgrade = false,
    this.upgradeStars = 0,
    this.upgradePrepaid = false,
    this.canTransfer = false,
    this.transferStars = 0,
    this.forSale = 0,
  });

  /// May be given to someone else; [transferStars] is the fee (0 = free).
  final bool canTransfer;
  final int transferStars;

  /// Current resale price in Stars (0: not for sale).
  final int forSale;
  final bool canUpgrade;

  /// Stars an upgrade costs (0 when the sender prepaid it).
  final int upgradeStars;
  final bool upgradePrepaid;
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
enum BusinessAudience { everyone, newChats, contacts, nonContacts, chosen }

final class BusinessAutoReply {
  const BusinessAutoReply({
    required this.shortcutId,
    required this.audience,
    this.inactivityDays = 7,
    this.schedule = AwaySchedule.always,
    this.offlineOnly = false,
    this.customStart,
    this.customEnd,
    this.chatIds = const [],
  });
  final int shortcutId;
  final BusinessAudience audience;

  /// Used when [audience] is [BusinessAudience.chosen]: the exact chats.
  final List<int> chatIds;

  /// Greeting only: 7, 14, 21 or 28.
  final int inactivityDays;

  /// Away message only.
  final AwaySchedule schedule;
  final bool offlineOnly;
  final DateTime? customStart;
  final DateTime? customEnd;
}

/// The "intro" shown when someone opens an empty chat with the business.
final class BusinessIntro {
  const BusinessIntro({
    required this.title,
    required this.message,
    this.stickerPath,
  });

  /// A local .webp/.tgs sticker file to send with the intro; null keeps none.
  final String? stickerPath;
  final String title;
  final String message;
}

/// A chatbot that answers customers for the business.
final class BusinessBot {
  const BusinessBot({
    required this.userId,
    required this.name,
    required this.audience,
    required this.canReply,
    required this.canRead,
    this.chatIds = const [],
  });
  final List<int> chatIds;
  final int userId;
  final String name;
  final BusinessAudience audience;
  final bool canReply;
  final bool canRead;
}

final class BusinessSettings {
  const BusinessSettings({
    this.intro,
    this.bot,
    this.timeZoneId = '',
    this.hours = const [],
    this.address = '',
    this.greeting,
    this.away,
    this.chatLinks = const [],
  });
  final BusinessIntro? intro;
  final BusinessBot? bot;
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

  /// Starts a giveaway that was already paid for (admins only).
  Future<void> launchGiveaway(
    int chatId,
    PrepaidGiveaway giveaway, {
    required DateTime winnersDate,
    bool onlyNewMembers = false,
    bool publicWinners = true,
    String prize = '',
  });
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

  /// Card-payable Star packs. Payment happens on Telegram's payment page.
  Future<List<StarOption>> starOptions();

  /// A web payment page for the pack (opened outside the app).
  Future<String> buyStarsUrl(StarOption option);

  Future<List<GiveawayOption>> giveawayOptions(int chatId);

  /// A web payment page that creates the giveaway once paid.
  Future<String> createGiveawayUrl(
    int chatId,
    GiveawayOption option,
    int winners, {
    required DateTime winnersDate,
    bool onlyNewMembers = false,
    bool publicWinners = true,
    String prize = '',
  });

  /// Gives a received gift to the user with this public username (may cost Stars).
  Future<void> transferGift(ReceivedGiftInfo gift, String username);

  /// Puts a unique gift up for sale; 0 takes it off sale.
  Future<void> setGiftPrice(ReceivedGiftInfo gift, int stars);

  /// Upgrades a received gift to a unique one (costs [ReceivedGiftInfo.upgradeStars]).
  Future<void> upgradeGift(ReceivedGiftInfo gift, {bool keepDetails = true});
  Future<List<ReceivedGiftInfo>> receivedGifts();

  // ---- Business
  Future<BusinessSettings> business();
  Future<List<TimeZoneOption>> timeZones();
  Future<void> setBusinessHours(String timeZoneId, List<OpenInterval> hours);
  Future<void> setBusinessAddress(String address);
  Future<void> setBusinessGreeting(BusinessAutoReply? greeting);
  Future<void> setBusinessAway(BusinessAutoReply? away);
  Future<void> setBusinessIntro(BusinessIntro? intro);

  /// Connects the chatbot with this public username (null removes it).
  Future<void> setBusinessBot({
    required String username,
    required BusinessAudience audience,
    required bool canReply,
    required bool canRead,
    List<int> chatIds = const [],
  });
  Future<void> removeBusinessBot(int botUserId);

  // ---- live streams
  Future<RtmpInfo> rtmpInfo(int chatId);
  Future<RtmpInfo> replaceRtmpKey(int chatId);
}

typedef TelegramExtrasFactory = TelegramExtrasGateway Function();
