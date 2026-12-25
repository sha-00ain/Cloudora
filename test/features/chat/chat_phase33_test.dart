import 'dart:async';

import 'package:cloudora/app/app_scope.dart';
import 'package:cloudora/data/io/external_launcher.dart';
import 'package:cloudora/data/io/location_provider.dart';
import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/auth/auth_controller.dart';
import 'package:cloudora/features/chat/conversation_controller.dart';
import 'package:cloudora/features/chat/conversation_view.dart';
import 'package:cloudora/features/chat/group_info_page.dart';
import 'package:cloudora/features/chat/manage_folders_page.dart';
import 'package:cloudora/features/chat/sticker_picker.dart';
import 'package:cloudora/features/security/data_controls_page.dart';
import 'package:cloudora/features/settings/settings_controller.dart';
import 'package:cloudora/integrations/telegram/tdlib_chat_gateway.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';
import '../../support/fakes.dart';
import '../../support/files_fixture.dart';

class _Loc implements LocationProvider {
  GeoPoint? point = (lat: 23.8, lng: 90.4);
  // ignore: close_sinks
  final controller = StreamController<GeoPoint>.broadcast();

  @override
  Future<GeoPoint?> current() async => point;

  @override
  Stream<GeoPoint> watch() => controller.stream;
}

class _Launcher implements ExternalLauncher {
  final opened = <Uri>[];
  bool ok = true;

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return ok;
  }
}

Widget host(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

ChatSummary groupChat() => ChatSummary(
  id: 10,
  title: 'Team',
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

void main() {
  group('TDLib gateway', () {
    late List<Map<String, dynamic>> sent;
    late Map<String, Map<String, dynamic>> replies;
    late TdlibChatGateway g;
    setUp(() {
      sent = [];
      replies = {
        'sendMessage': {
          '@type': 'message',
          'id': 7,
          'chat_id': 1,
          'is_outgoing': true,
          'date': 1,
          'content': {
            '@type': 'messageText',
            'text': {'text': 'x'},
          },
        },
      };
      g = TdlibChatGateway(
        request: (r, {Duration? timeout}) async {
          sent.add(r);
          return replies[r['@type']] ?? <String, dynamic>{'@type': 'ok'};
        },
        updates: const Stream.empty(),
        storageChatId: () async => null,
      );
    });

    test(
      'create folder sends a full folder with the new name format',
      () async {
        await g.createFolder('Work', [1, 2]);
        final f = sent.last['folder'] as Map;
        expect(sent.last['@type'], 'createChatFolder');
        expect(((f['name'] as Map)['text'] as Map)['text'], 'Work');
        expect(f['included_chat_ids'], [1, 2]);
        expect(f['color_id'], -1);
      },
    );

    test('rename keeps fields the app does not know', () async {
      replies['getChatFolder'] = {
        '@type': 'chatFolder',
        'name': {
          '@type': 'chatFolderName',
          'text': {'text': 'Old'},
        },
        'included_chat_ids': [5],
        'future_field': 'keep me',
      };
      await g.renameFolder(3, 'New');
      final edit = sent.last;
      expect(edit['@type'], 'editChatFolder');
      expect(edit['chat_folder_id'], 3);
      final f = edit['folder'] as Map;
      expect(f['future_field'], 'keep me');
      expect(f['included_chat_ids'], [5]);
      expect((((f['name'] as Map)['text']) as Map)['text'], 'New');
    });

    test('adding and removing a chat edits the lists', () async {
      replies['getChatFolder'] = {
        '@type': 'chatFolder',
        'included_chat_ids': [5],
        'pinned_chat_ids': [5],
        'excluded_chat_ids': [9],
      };
      await g.setChatInFolder(3, 9, included: true);
      var f = sent.last['folder'] as Map;
      expect(f['included_chat_ids'], [5, 9]);
      expect(f['excluded_chat_ids'], isEmpty);
      await g.setChatInFolder(3, 5, included: false);
      f = sent.last['folder'] as Map;
      expect(f['included_chat_ids'], isEmpty);
      expect(f['pinned_chat_ids'], isEmpty);
      await g.deleteFolder(3);
      expect(sent.last['@type'], 'deleteChatFolder');
      expect(sent.last['leave_chat_ids'], isEmpty);
    });

    test(
      'permissions are read and written back without losing fields',
      () async {
        replies['getChat'] = {
          '@type': 'chat',
          'id': 10,
          'title': 'T',
          'type': {'@type': 'chatTypeBasicGroup', 'basic_group_id': 1},
          'permissions': {
            '@type': 'chatPermissions',
            'can_send_basic_messages': true,
            'can_send_photos': true,
            'can_send_videos': true,
            'can_send_documents': true,
            'can_send_audios': true,
            'can_send_voice_notes': true,
            'can_send_video_notes': true,
            'can_send_polls': false,
            'can_create_topics': true,
          },
        };
        final p = await g.memberPermissions(10);
        expect(p.sendMessages, isTrue);
        expect(p.sendMedia, isTrue);
        expect(p.sendPolls, isFalse);
        expect(p.pinMessages, isFalse);
        await g.setMemberPermissions(
          10,
          p.copyWith(sendMedia: false, pinMessages: true),
        );
        final w = sent.last['permissions'] as Map;
        expect(sent.last['@type'], 'setChatPermissions');
        expect(w['can_send_photos'], false);
        expect(w['can_send_audios'], false);
        expect(w['can_pin_messages'], true);
        expect(w['can_create_topics'], true); // untouched
        expect(w['can_send_basic_messages'], true);
      },
    );

    test(
      'low-data sets the low preset for mobile and roaming, off restores medium',
      () async {
        replies['getAutoDownloadSettingsPresets'] = {
          'low': {'is_auto_download_enabled': false, 'tag': 'low'},
          'medium': {'is_auto_download_enabled': true, 'tag': 'medium'},
        };
        await g.setLowData(true);
        var sets = sent
            .where((r) => r['@type'] == 'setAutoDownloadSettings')
            .toList();
        expect(sets, hasLength(2));
        expect((sets.first['settings'] as Map)['tag'], 'low');
        expect(
          [for (final s in sets) (s['type'] as Map)['@type']],
          ['networkTypeMobile', 'networkTypeMobileRoaming'],
        );
        sent.clear();
        await g.setLowData(false);
        sets = sent
            .where((r) => r['@type'] == 'setAutoDownloadSettings')
            .toList();
        expect((sets.first['settings'] as Map)['tag'], 'medium');
      },
    );

    test('contacts and live location requests', () async {
      await g.clearImportedContacts();
      expect(sent.last['@type'], 'clearImportedContacts');
      await g.sendLiveLocation(1, 1.0, 2.0, 900);
      expect((sent.last['input_message_content'] as Map)['live_period'], 900);
      await g.updateLiveLocation(1, 7, 3.0, 4.0);
      expect(sent.last['@type'], 'editMessageLiveLocation');
      expect((sent.last['location'] as Map)['latitude'], 3.0);
      await g.stopLiveLocation(1, 7);
      expect(sent.last['@type'], 'editMessageLiveLocation');
      expect(sent.last.containsKey('location'), isFalse);
    });

    test('only still (WebP) stickers are listed', () async {
      replies['getInstalledStickerSets'] = {
        'sets': [
          {'id': '55', 'title': 'Cats'},
          {'title': 'broken'},
        ],
      };
      final sets = await g.stickerSets();
      expect(sets.single.id, 55);
      expect(sets.single.title, 'Cats');
      replies['getStickerSet'] = {
        'stickers': [
          {
            'format': {'@type': 'stickerFormatWebp'},
            'emoji': '😺',
            'width': 512,
            'height': 512,
            'sticker': {'id': 11},
          },
          {
            'format': {'@type': 'stickerFormatTgs'},
            'emoji': '🐱',
            'sticker': {'id': 12},
          },
          {
            'format': {'@type': 'stickerFormatWebm'},
            'emoji': '🐈',
            'sticker': {'id': 13},
          },
        ],
      };
      final st = await g.stickersOf(55);
      expect(st.map((s) => s.fileId), [11]);
      await g.sendSticker(1, st.first);
      final c = sent.last['input_message_content'] as Map;
      expect(c['@type'], 'inputMessageSticker');
      expect((c['sticker'] as Map)['id'], 11);
    });

    test('saved GIFs are listed and sent by file id', () async {
      replies['getSavedAnimations'] = {
        'animations': [
          {
            'duration': 3,
            'width': 200,
            'height': 100,
            'animation': {'id': 21},
            'thumbnail': {
              'file': {'id': 22},
            },
          },
          {'duration': 1},
        ],
      };
      final gifs = await g.savedGifs();
      expect(gifs.single.fileId, 21);
      expect(gifs.single.previewFileId, 22);
      await g.sendGif(1, gifs.single);
      final c = sent.last['input_message_content'] as Map;
      expect(c['@type'], 'inputMessageAnimation');
      expect((c['animation'] as Map)['id'], 21);
    });

    test('bots: inline query, mini app and callback buttons', () async {
      replies['getInlineQueryResults'] = {
        '@type': 'inlineQueryResults',
        'inline_query_id': '123',
        'results': [
          {
            '@type': 'inlineQueryResultArticle',
            'id': 'a1',
            'title': 'Hello',
            'description': 'world',
          },
          {'@type': 'inlineQueryResultPhoto', 'id': 'p2'},
        ],
      };
      final a = await g.inlineQuery(1, 77, 'hi');
      expect(a!.queryId, '123');
      expect(a.results.map((r) => r.title), ['Hello', '[Photo]']);
      await g.sendInlineResult(1, '123', 'a1');
      expect(sent.last['@type'], 'sendInlineQueryResultMessage');
      expect(sent.last['result_id'], 'a1');

      replies['openWebApp'] = {
        '@type': 'webAppInfo',
        'launch_id': 42,
        'url': 'https://app/x',
      };
      final s = await g.openWebApp(1, 77, 'https://app', 'Shop', {
        'text_color': 0,
      });
      expect(s!.launchId, 42);
      expect((sent.last['parameters'] as Map)['application_name'], 'Cloudora');
      await g.closeWebApp(42);
      expect(sent.last['web_app_launch_id'], 42);

      replies['getCallbackQueryAnswer'] = {
        '@type': 'callbackQueryAnswer',
        'text': 'Done',
        'show_alert': true,
      };
      final msg = ChatMessage(
        id: 9,
        chatId: 1,
        senderName: 'Bot',
        outgoing: false,
        date: DateTime(2026),
        kind: MessageKind.text,
        text: '',
      );
      final ans = await g.pressBotButton(
        msg,
        const BotButton(
          text: 'Yes',
          kind: BotButtonKind.callback,
          data: 'eQ==',
        ),
      );
      expect(ans!.alert, isTrue);
      expect((sent.last['payload'] as Map)['data'], 'eQ==');
      expect(
        await g.pressBotButton(
          msg,
          const BotButton(text: 'x', kind: BotButtonKind.url),
        ),
        isNull,
      );
    });

    test('payments: Stars invoice and provider page', () async {
      final msg = ChatMessage(
        id: 9,
        chatId: 1,
        senderName: 'Bot',
        outgoing: false,
        date: DateTime(2026),
        kind: MessageKind.text,
        text: '',
      );
      replies['getPaymentForm'] = {
        '@type': 'paymentForm',
        'id': 77,
        'product_info': {'title': 'Pass', 'description': 'One day'},
        'type': {'@type': 'paymentFormTypeStars', 'star_count': 50},
      };
      final stars = await g.paymentOffer(msg);
      expect(stars!.isStars, isTrue);
      expect(stars.total, 50);
      replies['sendPaymentForm'] = {'@type': 'paymentResult', 'success': true};
      expect(await g.payWithStars(msg, stars), isTrue);
      expect(sent.last['payment_form_id'], 77);

      replies['getPaymentForm'] = {
        '@type': 'paymentForm',
        'id': 78,
        'product_info': {'title': 'Shirt', 'description': ''},
        'type': {
          '@type': 'paymentFormTypeRegular',
          'invoice': {
            'currency': 'USD',
            'price_parts': [
              {'label': 'a', 'amount': 1000},
              {'label': 'b', 'amount': 250},
            ],
          },
          'payment_provider': {
            '@type': 'paymentProviderOther',
            'url': 'https://pay.example/x',
          },
        },
      };
      final card = await g.paymentOffer(msg);
      expect(card!.total, 1250);
      expect(card.providerUrl, 'https://pay.example/x');
      expect(await g.payWithStars(msg, card), isFalse);
    });

    test('post story: content type, privacy, period', () async {
      replies['getMe'] = {'@type': 'user', 'id': 42};
      await g.postStory(
        path: '/a.JPG',
        caption: 'hi',
        audience: StoryAudience.closeFriends,
        periodSeconds: 43200,
        keepOnProfile: true,
      );
      var r = sent.last;
      expect(r['@type'], 'postStory');
      expect((r['content'] as Map)['@type'], 'inputStoryContentPhoto');
      expect(
        (r['privacy_settings'] as Map)['@type'],
        'storyPrivacySettingsCloseFriends',
      );
      expect(r['active_period'], 43200);
      expect(r['is_posted_to_chat_page'], true);
      await g.postStory(
        path: '/a.mp4',
        caption: '',
        audience: StoryAudience.contacts,
        periodSeconds: 86400,
        keepOnProfile: false,
      );
      r = sent.last;
      expect((r['content'] as Map)['@type'], 'inputStoryContentVideo');
      await expectLater(
        g.postStory(
          path: '/a.pdf',
          caption: '',
          audience: StoryAudience.everyone,
          periodSeconds: 86400,
          keepOnProfile: false,
        ),
        throwsA(anything),
      );
      await expectLater(
        g.postStory(
          path: '/a.jpg',
          caption: '',
          audience: StoryAudience.everyone,
          periodSeconds: 5,
          keepOnProfile: false,
        ),
        throwsA(anything),
      );
    });

    test('disappearing photo: once, timer, and refusals', () async {
      await g.sendDisappearingPhoto(1, '/a.jpg', 0);
      var c = sent.last['input_message_content'] as Map;
      expect(
        (c['self_destruct_type'] as Map)['@type'],
        'messageSelfDestructTypeImmediately',
      );
      await g.sendDisappearingPhoto(1, '/a.PNG', 10);
      c = sent.last['input_message_content'] as Map;
      expect((c['self_destruct_type'] as Map)['self_destruct_time'], 10);
      await g.sendDisappearingPhoto(1, '/a.MP4', 0);
      c = sent.last['input_message_content'] as Map;
      expect(c['@type'], 'inputMessageVideo');
      expect(
        (c['self_destruct_type'] as Map)['@type'],
        'messageSelfDestructTypeImmediately',
      );
      await expectLater(
        g.sendDisappearingPhoto(1, '/a.pdf', 0),
        throwsA(anything),
      );
      await expectLater(
        g.sendDisappearingPhoto(1, '/a.jpg', 61),
        throwsA(anything),
      );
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

    test('share current location, or tell that it is unavailable', () async {
      final loc = _Loc();
      expect(await c.shareCurrentLocation(loc), isTrue);
      expect(g.locations.single, (1, 23.8, 90.4));
      loc.point = null;
      expect(await c.shareCurrentLocation(loc), isFalse);
      expect(c.notice, ConversationNotice.locationUnavailable);
    });

    test('live location sends, follows the phone, and stops', () async {
      final loc = _Loc();
      expect(await c.startLiveLocation(loc, 30), isFalse); // too short
      expect(await c.startLiveLocation(loc, 900), isTrue);
      expect(c.liveActive, isTrue);
      expect(await c.startLiveLocation(loc, 900), isFalse); // one at a time
      loc.controller.add((lat: 1.0, lng: 2.0));
      await Future<void>.delayed(Duration.zero);
      expect(g.liveCalls.where((x) => x.startsWith('update:')), hasLength(1));
      await c.stopLiveLocation();
      expect(c.liveActive, isFalse);
      expect(g.liveCalls.last, startsWith('stop:'));
      loc.controller.add((lat: 5.0, lng: 6.0));
      await Future<void>.delayed(Duration.zero);
      expect(g.liveCalls.where((x) => x.startsWith('update:')), hasLength(1));
    });

    test('live location needs a position', () async {
      final loc = _Loc()..point = null;
      expect(await c.startLiveLocation(loc, 900), isFalse);
      expect(c.liveActive, isFalse);
      expect(g.liveCalls, isEmpty);
    });

    test('disappearing photos only in normal one-to-one chats', () async {
      expect(await c.sendDisappearing('/a.jpg', 5), isTrue);
      expect(g.disappearing.single, (1, '/a.jpg', 5));
      expect(await c.sendDisappearing('/a.jpg', 99), isFalse);
      final secret = ConversationController(g, summary(2, secret: true));
      expect(await secret.sendDisappearing('/a.jpg', 5), isFalse);
      secret.dispose();
      final group = ConversationController(g, groupChat());
      expect(await group.sendDisappearing('/a.jpg', 5), isFalse);
      group.dispose();
    });

    test('stickers and GIFs are sent, failures reported', () async {
      expect(
        await c.sendSticker(const StickerItem(fileId: 4, emoji: '😺')),
        isTrue,
      );
      expect(await c.sendGif(const GifItem(fileId: 5)), isTrue);
      expect(g.stickersSent.single, (1, 4));
      expect(g.gifsSent.single, (1, 5));
      g.failExtra = true;
      expect(
        await c.sendSticker(const StickerItem(fileId: 4, emoji: '')),
        isFalse,
      );
      expect(c.notice, ConversationNotice.sendFailed);
    });
  });

  group('widgets', () {
    testWidgets('manage folders: create with chats, rename, delete', (
      tester,
    ) async {
      tall(tester);
      final g = FakeChatGateway();
      await tester.pumpWidget(
        host(
          ManageFoldersPage(
            gateway: g,
            chats: [
              summary(1, title: 'Ann'),
              summary(2, title: 'Bob'),
            ],
          ),
        ),
      );
      expect(find.textContaining('No folders yet'), findsOneWidget);
      await tester.tap(find.byKey(const Key('folder-create')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('folder-name-field')),
        'Work',
      );
      await tester.tap(find.byKey(const Key('folder-name-save')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('folder-chat-2')));
      await tester.tap(find.byKey(const Key('folder-chats-done')));
      await tester.pumpAndSettle();
      expect(g.folderCalls, ['create:Work:2']);
    });

    testWidgets('manage folders: an empty name creates nothing', (
      tester,
    ) async {
      tall(tester);
      final g = FakeChatGateway();
      await tester.pumpWidget(
        host(ManageFoldersPage(gateway: g, chats: const [])),
      );
      await tester.tap(find.byKey(const Key('folder-create')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('folder-name-save')));
      await tester.pumpAndSettle();
      expect(g.folderCalls, isEmpty);
    });

    testWidgets('group permissions: toggle and save', (tester) async {
      tall(tester);
      final g = FakeChatGateway()
        ..detailsValue = const ChatDetails(
          title: 'Team',
          description: '',
          memberCount: 2,
          rights: MyChatRights(isAdmin: true, canRestrict: true),
        );
      await tester.pumpWidget(
        host(GroupInfoPage(gateway: g, chat: groupChat())),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('group-permissions')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('perm-pin')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('perm-save')));
      await tester.pumpAndSettle();
      expect(g.permissionWrites.single.pinMessages, isTrue);
      expect(g.permissionWrites.single.sendMessages, isTrue);
    });

    testWidgets('group: add a bot as admin, and a missing bot is reported', (
      tester,
    ) async {
      tall(tester);
      final g = FakeChatGateway()
        ..detailsValue = const ChatDetails(
          title: 'Team',
          description: '',
          memberCount: 2,
          rights: MyChatRights(isAdmin: true, canInvite: true),
        );
      await tester.pumpWidget(
        host(GroupInfoPage(gateway: g, chat: groupChat())),
      );
      await tester.pumpAndSettle();
      Future<void> addBot() async {
        await tester.ensureVisible(find.byKey(const Key('group-add-bot')));
        await tester.tap(find.byKey(const Key('group-add-bot')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('group-bot-name')),
          '@helper_bot',
        );
        await tester.tap(find.byKey(const Key('group-bot-admin')));
        await tester.tap(find.byKey(const Key('group-bot-add')));
        await tester.pumpAndSettle();
      }

      await addBot();
      expect(find.text('No bot with that username'), findsOneWidget);
      expect(g.adminCalls, isEmpty);

      g.botFound = (userId: 77, name: 'Helper');
      await tester.pump(const Duration(seconds: 5));
      await addBot();
      expect(g.adminCalls.single, (g.adminCalls.single.$1, 77, true));
    });

    testWidgets('sticker picker lists stickers and GIFs', (tester) async {
      tall(tester);
      final g = FakeChatGateway()
        ..sets = const [
          StickerSetInfo(id: 1, title: 'Cats'),
          StickerSetInfo(id: 2, title: 'Dogs'),
        ]
        ..stickersBySet = {
          1: [const StickerItem(fileId: 11, emoji: '😺')],
          2: [const StickerItem(fileId: 21, emoji: '🐶')],
        }
        ..gifs = const [GifItem(fileId: 31)];
      StickerChoice? result;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await pickStickerOrGif(context, g),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sticker-11')), findsOneWidget);
      await tester.tap(find.byKey(const Key('sticker-set-2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sticker-21')), findsOneWidget);
      await tester.tap(find.text('Saved GIFs'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('gif-31')));
      await tester.pumpAndSettle();
      expect(result, isA<PickedGif>());
    });

    testWidgets('chat menu: pick a sticker sends it', (tester) async {
      tall(tester);
      final g = FakeChatGateway()
        ..sets = const [StickerSetInfo(id: 1, title: 'Cats')]
        ..stickersBySet = {
          1: [const StickerItem(fileId: 11, emoji: '😺')],
        };
      await tester.pumpWidget(
        host(
          Scaffold(
            body: ConversationView(
              gateway: g,
              chat: summary(1),
              picker: FakePicker(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('chat-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat-stickers')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sticker-11')));
      await tester.pumpAndSettle();
      expect(g.stickersSent.single, (1, 11));
    });

    testWidgets('chat menu: share my location and live location', (
      tester,
    ) async {
      tall(tester);
      final g = FakeChatGateway();
      final loc = _Loc();
      await tester.pumpWidget(
        host(
          Scaffold(
            body: ConversationView(
              gateway: g,
              chat: summary(1),
              picker: FakePicker(),
              location: loc,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('chat-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat-location')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('location-here')));
      await tester.pumpAndSettle();
      expect(g.locations.single, (1, 23.8, 90.4));
      await tester.tap(find.byKey(const Key('chat-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat-location')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('location-live-60')));
      await tester.pumpAndSettle();
      expect(g.liveCalls.single, 'send:1:23.8:90.4:3600');
      expect(find.byKey(const Key('live-stop')), findsOneWidget);
      await tester.tap(find.byKey(const Key('live-stop')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('live-stop')), findsNothing);
      expect(g.liveCalls.last, startsWith('stop:'));
    });

    testWidgets('chat menu: disappearing photo asks the timer then the file', (
      tester,
    ) async {
      tall(tester);
      final g = FakeChatGateway();
      final picker = FakePicker()..next = ['/tmp/a.jpg'];
      await tester.pumpWidget(
        host(
          Scaffold(
            body: ConversationView(
              gateway: g,
              chat: summary(1),
              picker: picker,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('chat-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat-disappearing')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('disappear-once')));
      await tester.pumpAndSettle();
      expect(g.disappearing.single, (1, '/tmp/a.jpg', 0));
    });

    testWidgets('chat menu: Call in Telegram opens the official app', (
      tester,
    ) async {
      tall(tester);
      final g = FakeChatGateway();
      final launcher = _Launcher();
      final chat = ChatSummary(
        id: 1,
        title: 'Ann',
        kind: ChatKind.person,
        lastKind: null,
        lastText: '',
        lastDate: null,
        unread: 0,
        muted: false,
        pinned: false,
        order: 1,
        avatarFileId: null,
        canSend: true,
        userId: 42,
      );
      await tester.pumpWidget(
        host(
          Scaffold(
            body: ConversationView(
              gateway: g,
              chat: chat,
              picker: FakePicker(),
              launcher: launcher,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('chat-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat-call-telegram')));
      await tester.pumpAndSettle();
      expect(launcher.opened.single.toString(), 'tg://user?id=42');
      launcher.ok = false;
      await tester.tap(find.byKey(const Key('chat-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat-call-telegram')));
      await tester.pumpAndSettle();
      expect(
        find.text('The official Telegram app could not be opened.'),
        findsOneWidget,
      );
    });

    testWidgets('no Call in Telegram without a user id or in secret chats', (
      tester,
    ) async {
      tall(tester);
      final g = FakeChatGateway();
      await tester.pumpWidget(
        host(
          Scaffold(
            body: ConversationView(
              gateway: g,
              chat: summary(1),
              picker: FakePicker(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('chat-more')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat-call-telegram')), findsNothing);
    });

    testWidgets('data controls: low-data switch and clearing contacts', (
      tester,
    ) async {
      tall(tester);
      final g = FakeChatGateway();
      final settings = SettingsController();
      final authGateway = FakeAuthGateway();
      final auth = AuthController(authGateway);
      addTearDown(() async {
        auth.dispose();
        await authGateway.dispose();
      });
      await tester.pumpWidget(
        AppScope(
          auth: auth,
          settings: settings,
          child: host(DataControlsPage(gatewayFactory: () => g)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('low-data')));
      await tester.pumpAndSettle();
      expect(g.lowDataCalls, [true]);
      expect(settings.lowData, isTrue);
      await tester.tap(find.byKey(const Key('contacts-clear')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('contacts-clear-confirm')));
      await tester.pumpAndSettle();
      expect(g.clearedContacts, 1);
      g.failExtra = true;
      await tester.tap(find.byKey(const Key('low-data')));
      await tester.pumpAndSettle();
      expect(settings.lowData, isTrue); // not changed when Telegram refused
    });
  });
}
