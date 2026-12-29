import 'package:cloudora/data/io/biometric_auth.dart';
import 'package:cloudora/data/io/text_reader.dart';
import 'package:cloudora/data/io/voice_recorder.dart';
import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/domain/security/passcode_service.dart';
import 'package:cloudora/features/chat/chat_extras.dart';
import 'package:cloudora/features/chat/conversation_controller.dart';
import 'package:cloudora/features/chat/conversation_view.dart';
import 'package:cloudora/features/chat/group_info_controller.dart';
import 'package:cloudora/features/chat/group_info_page.dart';
import 'package:cloudora/integrations/telegram/tdlib_chat_gateway.dart';
import 'package:cloudora/integrations/telegram/tdlib_chat_mapper.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';
import '../../support/files_fixture.dart';

class _Recorder implements VoiceRecorder {
  bool allow = true;
  VoiceClip? clip = (path: '/tmp/none.ogg', seconds: 3);
  var started = 0;
  var cancelled = 0;

  @override
  Future<bool> start() async {
    started++;
    return allow;
  }

  @override
  Future<VoiceClip?> stop() async => clip;

  @override
  Future<void> cancel() async => cancelled++;

  @override
  Future<void> dispose() async {}
}

class _Reader implements TextReader {
  final spoken = <(String, String)>[];
  bool ok = true;

  @override
  Future<bool> speak(String text, String languageCode) async {
    spoken.add((text, languageCode));
    return ok;
  }

  @override
  Future<void> stop() async {}
}

class _Bio implements BiometricAuth {
  bool supported = true;
  bool accept = true;
  var prompts = 0;

  @override
  Future<bool> available() async => supported;

  @override
  Future<bool> authenticate(String reason) async {
    prompts++;
    return accept;
  }
}

class _Store implements PasscodeStore {
  PasscodeRecord? rec;

  @override
  Future<PasscodeRecord?> read() async => rec;

  @override
  Future<void> write(PasscodeRecord record) async => rec = record;

  @override
  Future<void> clear() async => rec = null;
}

Widget host(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> longPressBubble(WidgetTester tester, String text) async {
  final card = find
      .ancestor(of: find.text(text), matching: find.byType(Card))
      .first;
  await tester.longPressAt(tester.getTopLeft(card) + const Offset(3, 3));
}

void main() {
  group('call records', () {
    test('call messages are shown as readable text', () {
      expect(
        mapContent({
          '@type': 'messageCall',
          'is_video': false,
          'duration': 125,
          'discard_reason': {'@type': 'callDiscardReasonHungUp'},
        }).text,
        '📞 Call (ended, 2:05)',
      );
      expect(
        mapContent({
          '@type': 'messageCall',
          'is_video': true,
          'duration': 0,
          'discard_reason': {'@type': 'callDiscardReasonMissed'},
        }).text,
        '📹 Video call (missed)',
      );
      expect(
        mapContent({
          '@type': 'messageCall',
          'duration': 3,
          'discard_reason': {'@type': 'callDiscardReasonDeclined'},
        }).text,
        '📞 Call (declined, 0:03)',
      );
    });
  });

  group('coordinates', () {
    test('parse with comma, reject out of range and text', () {
      expect(parseCoordinate('23,81', -90, 90), 23.81);
      expect(parseCoordinate(' -90 ', -90, 90), -90);
      expect(parseCoordinate('91', -90, 90), isNull);
      expect(parseCoordinate('abc', -90, 90), isNull);
      expect(parseCoordinate('NaN', -90, 90), isNull);
      expect(parseCoordinate('', -180, 180), isNull);
    });
  });

  group('controller', () {
    late FakeChatGateway g;
    late ConversationController c;
    setUp(() async {
      g = FakeChatGateway();
      c = ConversationController(g, summary(1));
      await c.start();
    });
    tearDown(() => c.dispose());

    test('location is validated before sending', () async {
      expect(await c.sendLocation(100, 0), isFalse);
      expect(await c.sendLocation(0, 181), isFalse);
      expect(await c.sendLocation(23.8, 90.4), isTrue);
      expect(g.locations.single, (1, 23.8, 90.4));
    });

    test(
      'voice notes under one second are refused, failures are reported',
      () async {
        expect(await c.sendVoice('/x.ogg', 0), isFalse);
        expect(await c.sendVoice('/x.ogg', 4), isTrue);
        expect(g.voiceNotes.single, (1, '/x.ogg', 4));
        g.failExtra = true;
        expect(await c.sendVoice('/x.ogg', 4), isFalse);
        expect(c.notice, ConversationNotice.sendFailed);
      },
    );
  });

  group('TDLib gateway', () {
    late List<Map<String, dynamic>> sent;
    late Map<String, Map<String, dynamic>> replies;
    late TdlibChatGateway g;
    setUp(() {
      sent = [];
      replies = {};
      g = TdlibChatGateway(
        request: (r, {Duration? timeout}) async {
          sent.add(r);
          return replies[r['@type']] ?? <String, dynamic>{'@type': 'ok'};
        },
        updates: const Stream.empty(),
        storageChatId: () async => null,
      );
    });

    test('report maps every TDLib result', () async {
      replies['reportChat'] = {'@type': 'reportChatResultOk'};
      expect((await g.report(1)).kind, ReportStepKind.done);
      replies['reportChat'] = {'@type': 'reportChatResultMessagesRequired'};
      expect((await g.report(1)).kind, ReportStepKind.messagesRequired);
      replies['reportChat'] = {
        '@type': 'reportChatResultOptionRequired',
        'title': 'Why?',
        'options': [
          {'id': 'AQ==', 'text': 'Spam'},
          {'id': 5, 'text': 'bad id is skipped'},
        ],
      };
      final o = await g.report(1);
      expect(o.kind, ReportStepKind.options);
      expect(o.title, 'Why?');
      expect(o.options.single.id, 'AQ==');
      replies['reportChat'] = {
        '@type': 'reportChatResultTextRequired',
        'option_id': 'Ag==',
        'is_optional': true,
      };
      final t = await g.report(1, optionId: 'AQ==');
      expect(t.kind, ReportStepKind.textRequired);
      expect(t.optionId, 'Ag==');
      expect(t.optional, isTrue);
      expect(sent.last['option_id'], 'AQ==');
      replies['reportChat'] = {'@type': 'weird'};
      await expectLater(g.report(1), throwsA(anything));
    });

    test('admin, location and voice note requests', () async {
      replies['sendMessage'] = {
        '@type': 'message',
        'id': 7,
        'chat_id': 1,
        'is_outgoing': true,
        'date': 1,
        'content': {
          '@type': 'messageText',
          'text': {'text': 'x'},
        },
      };
      await g.setAdmin(1, 9, admin: true);
      var status = sent.last['status'] as Map;
      expect(status['@type'], 'chatMemberStatusAdministrator');
      expect((status['rights'] as Map)['can_promote_members'], false);
      await g.setAdmin(1, 9, admin: false);
      expect((sent.last['status'] as Map)['@type'], 'chatMemberStatusMember');
      await g.sendLocation(1, 1.5, 2.5);
      var content = sent.last['input_message_content'] as Map;
      expect(content['@type'], 'inputMessageLocation');
      expect((content['location'] as Map)['latitude'], 1.5);
      await g.sendVoiceNote(1, '/v.ogg', 5);
      content = sent.last['input_message_content'] as Map;
      expect(content['@type'], 'inputMessageVoiceNote');
      expect(content['duration'], 5);
      expect((content['voice_note'] as Map)['path'], '/v.ogg');
    });

    test('promote right is read from the admin rights', () {
      expect(
        TdlibChatGateway.rightsOf({
          '@type': 'chatMemberStatusAdministrator',
          'rights': {'can_promote_members': true},
        }).canPromote,
        isTrue,
      );
      expect(
        TdlibChatGateway.rightsOf({
          '@type': 'chatMemberStatusCreator',
        }).canPromote,
        isTrue,
      );
    });
  });

  group('group admin rights', () {
    test('controller promotes and demotes, never owners', () async {
      final g = FakeChatGateway()
        ..detailsValue = const ChatDetails(
          title: 'T',
          description: '',
          memberCount: 3,
          rights: MyChatRights(
            isAdmin: true,
            canPromote: true,
            canRestrict: true,
          ),
        )
        ..memberList = const [
          ChatMember(userId: 1, name: 'Ann', role: MemberRole.member),
          ChatMember(userId: 2, name: 'Bob', role: MemberRole.admin),
          ChatMember(userId: 3, name: 'Cy', role: MemberRole.owner),
        ];
      final c = GroupInfoController(g, summary(10));
      await c.load();
      expect(await c.setAdmin(c.members[0], admin: true), isTrue);
      expect(c.members[0].role, MemberRole.admin);
      expect(await c.setAdmin(c.members[1], admin: false), isTrue);
      expect(c.members[1].role, MemberRole.member);
      expect(await c.setAdmin(c.members[2], admin: false), isFalse);
      expect(
        await c.setAdmin(c.members[0], admin: true),
        isFalse,
      ); // already admin
      expect(g.adminCalls, [(10, 1, true), (10, 2, false)]);
      c.dispose();
    });

    test('without the promote right nothing is sent', () async {
      final g = FakeChatGateway()
        ..memberList = const [
          ChatMember(userId: 1, name: 'Ann', role: MemberRole.member),
        ];
      final c = GroupInfoController(g, summary(10));
      await c.load();
      expect(await c.setAdmin(c.members[0], admin: true), isFalse);
      expect(g.adminCalls, isEmpty);
      c.dispose();
    });
  });

  group('report flow', () {
    testWidgets('options, then details text, then done', (tester) async {
      tall(tester);
      final g = FakeChatGateway()
        ..reportSteps = const [
          ReportStep.options('Why?', [ReportOption(id: 'a', text: 'Spam')]),
          ReportStep.textRequired('a'),
          ReportStep.done(),
        ];
      var result = false;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await runReportFlow(context, g, 5, messageIds: [9]),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('report-option-a')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('report-text')),
        'it is spam',
      );
      await tester.tap(find.byKey(const Key('report-text-send')));
      await tester.pumpAndSettle();
      expect(result, isTrue);
      expect(g.reportCalls.map((c) => c.$2), ['', 'a', 'a']);
      expect(g.reportCalls.last.$4, 'it is spam');
      expect(g.reportCalls.first.$3, [9]);
    });

    testWidgets('closing the options stops the report', (tester) async {
      tall(tester);
      final g = FakeChatGateway()
        ..reportSteps = const [
          ReportStep.options('Why?', [ReportOption(id: 'a', text: 'Spam')]),
        ];
      bool? result;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await runReportFlow(context, g, 5),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5)); // tap the barrier
      await tester.pumpAndSettle();
      expect(result, isFalse);
      expect(g.reportCalls, hasLength(1));
    });

    testWidgets('chat menu report reaches the gateway and thanks the user', (
      tester,
    ) async {
      tall(tester);
      final g = FakeChatGateway();
      await tester.pumpWidget(
        host(
          ConversationView(gateway: g, chat: summary(1), picker: FakePicker()),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('chat-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat-report')));
      await tester.pumpAndSettle();
      expect(g.reportCalls.single.$1, 1);
      expect(
        find.text('Thank you. Telegram received your report.'),
        findsOneWidget,
      );
    });

    testWidgets('own messages have no report entry', (tester) async {
      tall(tester);
      final g = FakeChatGateway()
        ..pages = [message(1, text: 'mine', outgoing: true)];
      await tester.pumpWidget(
        host(
          ConversationView(gateway: g, chat: summary(1), picker: FakePicker()),
        ),
      );
      await tester.pump();
      await tester.pump();
      await longPressBubble(tester, 'mine');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('msg-report')), findsNothing);
      expect(find.byKey(const Key('msg-read-aloud')), findsOneWidget);
    });
  });

  group('chat widgets', () {
    testWidgets('location dialog sends valid coordinates only', (tester) async {
      tall(tester);
      final g = FakeChatGateway();
      await tester.pumpWidget(
        host(
          ConversationView(gateway: g, chat: summary(1), picker: FakePicker()),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('chat-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat-location')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('location-typed')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('location-lat')), '95');
      await tester.enterText(find.byKey(const Key('location-lng')), '90');
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('location-send')))
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byKey(const Key('location-lat')), '23.8');
      await tester.pump();
      await tester.tap(find.byKey(const Key('location-send')));
      await tester.pumpAndSettle();
      expect(g.locations.single, (1, 23.8, 90.0));
    });

    testWidgets('read aloud uses the app language', (tester) async {
      tall(tester);
      final g = FakeChatGateway()..pages = [message(1, text: 'hola')];
      final r = _Reader();
      await tester.pumpWidget(
        host(
          ConversationView(
            gateway: g,
            chat: summary(1),
            picker: FakePicker(),
            reader: r,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await longPressBubble(tester, 'hola');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('msg-read-aloud')));
      await tester.pumpAndSettle();
      expect(r.spoken.single, ('hola', 'en'));
    });

    testWidgets('read aloud without a voice shows a hint', (tester) async {
      tall(tester);
      final g = FakeChatGateway()..pages = [message(1, text: 'hola')];
      final r = _Reader()..ok = false;
      await tester.pumpWidget(
        host(
          ConversationView(
            gateway: g,
            chat: summary(1),
            picker: FakePicker(),
            reader: r,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await longPressBubble(tester, 'hola');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('msg-read-aloud')));
      await tester.pumpAndSettle();
      expect(find.textContaining('no voice'), findsOneWidget);
    });

    testWidgets('voice: record, stop and send', (tester) async {
      tall(tester);
      final g = FakeChatGateway();
      final rec = _Recorder();
      await tester.pumpWidget(
        host(
          ConversationView(
            gateway: g,
            chat: summary(1),
            picker: FakePicker(),
            recorder: rec,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('voice-record')));
      await tester.pump();
      expect(rec.started, 1);
      expect(find.byKey(const Key('voice-cancel')), findsOneWidget);
      await tester.tap(find.byKey(const Key('voice-record')));
      await tester.pumpAndSettle();
      expect(g.voiceNotes.single.$3, 3);
      expect(find.byKey(const Key('voice-cancel')), findsNothing);
    });

    testWidgets('voice: cancel discards, a denied permission shows a message', (
      tester,
    ) async {
      tall(tester);
      final g = FakeChatGateway();
      final rec = _Recorder();
      await tester.pumpWidget(
        host(
          ConversationView(
            gateway: g,
            chat: summary(1),
            picker: FakePicker(),
            recorder: rec,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('voice-record')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('voice-cancel')));
      await tester.pumpAndSettle();
      expect(rec.cancelled, 1);
      expect(g.voiceNotes, isEmpty);
      rec.allow = false;
      await tester.tap(find.byKey(const Key('voice-record')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Recording is not possible'), findsOneWidget);
      expect(find.byKey(const Key('voice-cancel')), findsNothing);
    });

    testWidgets('voice: a too short clip is not sent', (tester) async {
      tall(tester);
      final g = FakeChatGateway();
      final rec = _Recorder()..clip = null;
      await tester.pumpWidget(
        host(
          ConversationView(
            gateway: g,
            chat: summary(1),
            picker: FakePicker(),
            recorder: rec,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('voice-record')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('voice-record')));
      await tester.pumpAndSettle();
      expect(g.voiceNotes, isEmpty);
      expect(find.text('The recording was too short.'), findsOneWidget);
    });

    testWidgets('admin menu: make admin from the member list', (tester) async {
      tall(tester);
      final g = FakeChatGateway()
        ..detailsValue = const ChatDetails(
          title: 'T',
          description: '',
          memberCount: 1,
          rights: MyChatRights(isAdmin: true, canPromote: true),
        )
        ..memberList = const [
          ChatMember(userId: 1, name: 'Ann', role: MemberRole.member),
        ];
      final chat = ChatSummary(
        id: 10,
        title: 'T',
        kind: ChatKind.group,
        lastKind: null,
        lastText: '',
        lastDate: null,
        unread: 0,
        muted: false,
        pinned: false,
        order: 1,
        avatarFileId: null,
        canSend: true,
      );
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: GroupInfoPage(gateway: g, chat: chat),
        ),
      );
      await tester.pumpAndSettle();
      await tester.longPress(find.byKey(const Key('member-1')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('member-remove')),
        findsNothing,
      ); // no restrict right
      await tester.tap(find.byKey(const Key('member-make-admin')));
      await tester.pumpAndSettle();
      expect(g.adminCalls, [(10, 1, true)]);
      expect(find.text('Admin'), findsOneWidget);
    });
  });

  group('biometric unlock', () {
    Future<(PasscodeService, _Bio)> setup({bool supported = true}) async {
      final bio = _Bio()..supported = supported;
      final s = PasscodeService(_Store(), iterations: 1, biometric: bio);
      await s.load();
      await s.setPasscode('1234');
      return (s, bio);
    }

    test(
      'needs a passcode, support and a successful check to turn on',
      () async {
        final (s, bio) = await setup();
        expect(s.biometricSupported, isTrue);
        bio.accept = false;
        expect(await s.setBiometric(true), isFalse);
        expect(s.biometricEnabled, isFalse);
        bio.accept = true;
        expect(await s.setBiometric(true), isTrue);
        expect(s.biometricEnabled, isTrue);
        expect(await s.setBiometric(false), isTrue);
        expect(s.biometricEnabled, isFalse);
      },
    );

    test('unsupported phones cannot enable it', () async {
      final (s, _) = await setup(supported: false);
      expect(s.biometricSupported, isFalse);
      expect(await s.setBiometric(true), isFalse);
    });

    test('unlocks the real mode and only while locked and enabled', () async {
      final (s, bio) = await setup();
      s.lock();
      expect(await s.unlockWithBiometric(), isFalse); // not enabled
      expect(bio.prompts, 0);
      await s.setBiometric(true);
      s.lock();
      bio.accept = false;
      expect(await s.unlockWithBiometric(), isFalse);
      expect(s.locked, isTrue);
      bio.accept = true;
      expect(await s.unlockWithBiometric(), isTrue);
      expect(s.locked, isFalse);
      expect(s.inDecoyMode, isFalse);
      expect(await s.unlockWithBiometric(), isFalse); // already open
    });

    test('is not used during a wrong-passcode lock-out', () async {
      final (s, bio) = await setup();
      await s.setBiometric(true);
      s.lock();
      for (var i = 0; i < 5; i++) {
        await s.unlock('0000');
      }
      expect(s.waitRemaining, isNotNull);
      final before = bio.prompts;
      expect(await s.unlockWithBiometric(), isFalse);
      expect(bio.prompts, before);
    });

    test('the choice is saved with the record', () async {
      final store = _Store();
      final bio = _Bio();
      final s = PasscodeService(store, iterations: 1, biometric: bio);
      await s.load();
      await s.setPasscode('1234');
      await s.setBiometric(true);
      expect(store.rec!.biometric, isTrue);
      expect(PasscodeRecord.fromJson(store.rec!.toJson()).biometric, isTrue);
      final again = PasscodeService(store, iterations: 1, biometric: bio);
      await again.load();
      expect(again.biometricEnabled, isTrue);
    });
  });
}
