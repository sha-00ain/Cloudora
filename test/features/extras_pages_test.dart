import 'package:cloudora/domain/chat/telegram_extras.dart';
import 'package:cloudora/features/extras/boost_page.dart';
import 'package:cloudora/features/extras/quick_replies_page.dart';
import 'package:cloudora/features/extras/rtmp_dialog.dart';
import 'package:cloudora/features/extras/saved_topics_page.dart';
import 'package:cloudora/features/extras/stars_page.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fake implements TelegramExtrasGateway {
  final replies = <QuickReply>[
    const QuickReply(id: 1, name: 'hello', count: 1, firstText: 'Hi there'),
  ];
  final log = <String>[];
  bool fail = false;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');

  @override
  Future<List<QuickReply>> quickReplies() async {
    if (fail) throw const ExtrasException('PREMIUM_REQUIRED');
    return replies;
  }

  @override
  Future<void> createQuickReply(String name, String firstText) async {
    log.add('create:$name:$firstText');
    replies.add(QuickReply(id: 2, name: name, count: 1, firstText: firstText));
  }

  @override
  Future<List<SavedTopic>> savedTopics() async => [
    SavedTopic(
      id: 1,
      kind: SavedTopicKind.myNotes,
      title: '',
      pinned: true,
      lastText: 'note',
      date: DateTime(2026),
    ),
    SavedTopic(
      id: 2,
      kind: SavedTopicKind.fromChat,
      title: 'Ann',
      pinned: false,
      lastText: 'x',
      date: DateTime(2026),
    ),
  ];

  @override
  Future<BoostStatus> boostStatus(int chatId) async => const BoostStatus(
    level: 2,
    boosts: 7,
    currentLevelBoosts: 5,
    nextLevelBoosts: 10,
    link: 'https://t.me/c?boost',
    premiumMembers: 3,
    premiumPercent: 10,
    myBoostSlots: [],
    prepaid: [
      PrepaidGiveaway(id: 9, winners: 5, months: 3, stars: 0, boosts: 10),
    ],
  );

  @override
  Future<void> launchGiveaway(
    int chatId,
    PrepaidGiveaway giveaway, {
    required DateTime winnersDate,
    bool onlyNewMembers = false,
    bool publicWinners = true,
    String prize = '',
  }) async => log.add('giveaway:${giveaway.id}:$onlyNewMembers');

  @override
  Future<List<BoostSlot>> boostSlots() async => const [
    BoostSlot(id: 1, boostedChatId: 0),
  ];

  @override
  Future<List<Booster>> boosters(int chatId) async => const [
    Booster(name: 'Zed', count: 1),
  ];

  @override
  Future<void> boostChat(int chatId, List<int> slotIds) async =>
      log.add('boost:$chatId:$slotIds');

  @override
  Future<StarsOverview> stars({String offset = ''}) async =>
      const StarsOverview(balance: 150, transactions: []);

  @override
  Future<List<ReceivedGiftInfo>> receivedGifts() async => [
    ReceivedGiftInfo(
      id: 'r1',
      from: 'Ann',
      text: '',
      stars: 10,
      date: DateTime(2026),
      upgraded: false,
      canUpgrade: true,
      upgradeStars: 30,
    ),
  ];

  @override
  Future<void> upgradeGift(
    ReceivedGiftInfo gift, {
    bool keepDetails = true,
  }) async => log.add('upgrade:${gift.id}');

  @override
  Future<List<GiftOption>> gifts() async => const [
    GiftOption(id: 9, stars: 25, emoji: '🎁', limited: false, soldOut: false),
  ];

  @override
  Future<void> sendGift(
    int giftId,
    int userId, {
    String text = '',
    bool private = false,
  }) async => log.add('gift:$giftId:$userId');

  @override
  Future<RtmpInfo> rtmpInfo(int chatId) async =>
      const RtmpInfo(url: 'rtmps://x/s/', key: 'secret-key');
}

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

void main() {
  testWidgets('quick replies are listed and a new one is created', (
    tester,
  ) async {
    final g = _Fake();
    await tester.pumpWidget(_app(QuickRepliesPage(gateway: g)));
    await tester.pumpAndSettle();
    expect(find.text('/hello'), findsOneWidget);
    await tester.tap(find.byKey(const Key('qr-new')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('extras-text')), 'faq');
    await tester.tap(find.byKey(const Key('extras-text-ok')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('extras-text')), 'Answer');
    await tester.tap(find.byKey(const Key('extras-text-ok')));
    await tester.pumpAndSettle();
    expect(g.log, ['create:faq:Answer']);
    expect(find.text('/faq'), findsOneWidget);
  });

  testWidgets("Telegram's refusal is shown with a retry", (tester) async {
    final g = _Fake()..fail = true;
    await tester.pumpWidget(_app(QuickRepliesPage(gateway: g)));
    await tester.pumpAndSettle();
    expect(find.text('PREMIUM_REQUIRED'), findsOneWidget);
    g.fail = false;
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(find.text('/hello'), findsOneWidget);
  });

  testWidgets('saved topics show names for notes and chats', (tester) async {
    await tester.pumpWidget(_app(SavedTopicsPage(gateway: _Fake())));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('saved-topic-1')), findsOneWidget);
    expect(find.text('Ann'), findsOneWidget);
  });

  testWidgets('boost page shows the level and boosts with a free slot', (
    tester,
  ) async {
    final g = _Fake();
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(BoostPage(gateway: g, chatId: 4, title: 'Chan')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('boost-level')), findsOneWidget);
    await tester.tap(find.byKey(const Key('boost-now')));
    await tester.pumpAndSettle();
    expect(g.log, ['boost:4:[1]']);
  });

  testWidgets('stars page shows the balance', (tester) async {
    await tester.pumpWidget(_app(StarsPage(gateway: _Fake())));
    await tester.pumpAndSettle();
    expect(find.text('150'), findsOneWidget);
  });

  testWidgets('a gift is sent to the chosen user', (tester) async {
    final g = _Fake();
    await tester.pumpWidget(
      _app(GiftShopPage(gateway: g, userId: 5, userName: 'Ann')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gift-option-9')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('extras-text-ok')));
    await tester.pumpAndSettle();
    expect(g.log, ['gift:9:5']);
  });

  testWidgets('RTMP key stays hidden until revealed', (tester) async {
    final g = _Fake();
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showRtmpInfo(context, g, 1),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rtmp-url')), findsOneWidget);
    expect(find.text('secret-key'), findsNothing);
    await tester.tap(find.byIcon(Icons.visibility));
    await tester.pump();
    expect(find.text('secret-key'), findsOneWidget);
  });

  testWidgets('a prepaid giveaway can be started', (tester) async {
    final g = _Fake();
    tester.view.physicalSize = const Size(900, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(BoostPage(gateway: g, chatId: 4, title: 'Chan')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('giveaway-start-9')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('giveaway-ok')));
    await tester.pumpAndSettle();
    expect(g.log, ['giveaway:9:false']);
  });

  testWidgets('a received gift can be upgraded after confirming', (
    tester,
  ) async {
    final g = _Fake();
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(StarsPage(gateway: g)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gift-upgrade-r1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gift-upgrade-ok')));
    await tester.pumpAndSettle();
    expect(g.log, ['upgrade:r1']);
  });
}
