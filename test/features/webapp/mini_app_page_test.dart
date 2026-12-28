import 'dart:async';

import 'package:cloudora/data/io/biometric_auth.dart';
import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/webapp/mini_app_device.dart';
import 'package:cloudora/integrations/telegram/session_key_store.dart';
import 'package:cloudora/features/webapp/mini_app_page.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';

void main() {
  advancedTests();
  testWidgets('main button, back button and close follow the page', (
    tester,
  ) async {
    final g = FakeChatGateway();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MiniAppPage(
          session: const WebAppSession(
            url: 'https://example.com/app',
            launchId: 5,
            title: 'Shop',
          ),
          gateway: g,
          theme: const {'text_color': 0xFFFFFF},
        ),
      ),
    );
    final dyn = tester.state(find.byType(MiniAppPage)) as dynamic;
    expect(find.byKey(const Key('miniapp-main')), findsNothing);
    expect(find.byKey(const Key('miniapp-close')), findsOneWidget);

    await dyn.handleMessage(
      '{"type":"web_app_setup_main_button","data":"{\\"is_visible\\":true,\\"is_active\\":true,\\"text\\":\\"Pay\\"}"}',
    );
    await tester.pump();
    expect(find.text('Pay'), findsOneWidget);

    await dyn.handleMessage(
      '{"type":"web_app_setup_back_button","data":{"is_visible":true}}',
    );
    await tester.pump();
    expect(find.byKey(const Key('miniapp-back')), findsOneWidget);

    await dyn.handleMessage('not json');
    await dyn.handleMessage(
      '{"type":"web_app_setup_main_button","data":{"is_visible":false}}',
    );
    await tester.pump();
    expect(find.byKey(const Key('miniapp-main')), findsNothing);
  });

  testWidgets('closing the page tells Telegram to close the mini app', (
    tester,
  ) async {
    final g = FakeChatGateway();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MiniAppPage(
                  session: const WebAppSession(
                    url: 'https://example.com',
                    launchId: 9,
                    title: 'x',
                  ),
                  gateway: g,
                  theme: const {},
                ),
              ),
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('miniapp-close')));
    await tester.pumpAndSettle();
    expect(g.closedWebApps, [9]);
  });
}

class _MemSecrets implements SecretStore {
  final map = <String, String>{};
  @override
  Future<String?> read(String key) async => map[key];
  @override
  Future<void> write(String key, String value) async => map[key] = value;
  @override
  Future<void> delete(String key) async => map.remove(key);
  @override
  Future<void> deleteAll() async => map.clear();
}

class _Bio implements BiometricAuth {
  _Bio({this.ok = true});
  final bool ok;
  @override
  Future<bool> available() async => true;
  @override
  Future<bool> authenticate(String reason) async => ok;
}

class _Dev implements MiniAppDevice {
  _Dev(this.bio);
  final BiometricAuth bio;
  final ctl = StreamController<List<double>>.broadcast();
  void close() => unawaited(ctl.close());
  @override
  final _MemSecrets secrets = _MemSecrets();
  @override
  BiometricAuth get biometrics => bio;
  @override
  Stream<List<double>>? accelerometer(Duration every) => ctl.stream;
  @override
  Stream<List<double>>? gyroscope(Duration every) => null;
  @override
  Stream<List<double>>? orientation(Duration every) => null;
  var fullscreen = false;
  var canFull = true;
  final lockCalls = <bool>[];
  @override
  bool get canFullscreen => canFull;
  @override
  Future<void> setFullscreen({required bool on}) async => fullscreen = on;
  @override
  Future<void> lockOrientation({
    required bool locked,
    required bool landscape,
  }) async => lockCalls.add(locked);
  var fix = const DeviceFix(
    latitude: 23.8,
    longitude: 90.4,
    horizontalAccuracy: 5,
  );
  var locationOn = true;
  var settingsOpened = false;
  final downloads = <(Uri, String, bool)>[];
  String? downloadResult = '/tmp/file.bin';
  @override
  Future<bool> locationAvailable() async => locationOn;
  @override
  Future<DeviceFix?> location() async => locationOn ? fix : null;
  @override
  Future<void> openLocationSettings() async => settingsOpened = true;
  @override
  Future<String?> download(
    Uri url,
    String fileName, {
    bool temp = false,
  }) async {
    downloads.add((url, fileName, temp));
    return downloadResult;
  }
}

Future<Future<void> Function(String)> _page(
  WidgetTester tester,
  _Dev dev,
  List<(String, Object?)> events, {
  FakeChatGateway? gateway,
  String buttonText = '',
  Future<ChatSummary?> Function(BuildContext)? pick,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MiniAppPage(
        session: const WebAppSession(
          url: 'https://example.com',
          launchId: 1,
          title: 'Shop',
        ),
        gateway: gateway ?? FakeChatGateway(),
        botId: 7,
        buttonText: buttonText,
        pickChat: pick,
        theme: const {'text_color': 0xFFFFFF},
        device: dev,
        onEvent: (t, d) => events.add((t, d)),
      ),
    ),
  );
  final st = tester.state(find.byType(MiniAppPage)) as dynamic;
  return (String m) async => await st.handleMessage(m);
}

void advancedTests() {
  testWidgets('popup shows the buttons and reports the one pressed', (
    tester,
  ) async {
    final events = <(String, Object?)>[];
    final h = await _page(tester, _Dev(_Bio()), events);
    unawaited(
      h(
        '{"type":"web_app_open_popup","data":{"title":"Sure?","message":"Delete it?","buttons":[{"id":"y","type":"destructive","text":"Delete"},{"id":"n","type":"cancel"}]}}',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Delete it?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('popup-button-0')));
    await tester.pumpAndSettle();
    expect(events.last.$1, 'popup_closed');
    expect((events.last.$2! as Map<String, Object?>)['button_id'], 'y');
  });

  testWidgets('cloud storage saves, reads, lists and deletes', (tester) async {
    final events = <(String, Object?)>[];
    final dev = _Dev(_Bio());
    addTearDown(dev.close);
    final h = await _page(tester, dev, events);
    Map<String, Object?> r() => events.last.$2! as Map<String, Object?>;
    await h(
      '{"type":"web_app_invoke_custom_method","data":{"req_id":"1","method":"saveStorageValue","params":{"key":"a","value":"hello"}}}',
    );
    expect(r()['result'], true);
    await h(
      '{"type":"web_app_invoke_custom_method","data":{"req_id":"2","method":"getStorageValues","params":{"keys":["a","b"]}}}',
    );
    expect(r()['result'], {'a': 'hello', 'b': ''});
    await h(
      '{"type":"web_app_invoke_custom_method","data":{"req_id":"3","method":"getStorageKeys","params":{}}}',
    );
    expect(r()['result'], ['a']);
    await h(
      '{"type":"web_app_invoke_custom_method","data":{"req_id":"4","method":"saveStorageValue","params":{"key":"bad key","value":"x"}}}',
    );
    expect(r()['error'], 'KEY_INVALID');
    await h(
      '{"type":"web_app_invoke_custom_method","data":{"req_id":"5","method":"deleteStorageValues","params":{"keys":["a"]}}}',
    );
    await h(
      '{"type":"web_app_invoke_custom_method","data":{"req_id":"6","method":"getStorageKeys","params":{}}}',
    );
    expect(r()['result'], <String>[]);
    expect(dev.secrets.map.keys, contains('miniapp.storage.7'));
  });

  testWidgets('biometrics: ask once, authorise, keep a token', (tester) async {
    final events = <(String, Object?)>[];
    final h = await _page(tester, _Dev(_Bio()), events);
    Map<String, Object?> r() => events.last.$2! as Map<String, Object?>;
    await h('{"type":"web_app_biometry_get_info"}');
    expect(r()['available'], true);
    expect(r()['access_granted'], false);
    unawaited(
      h('{"type":"web_app_biometry_request_access","data":{"reason":"login"}}'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bio-allow')));
    await tester.pumpAndSettle();
    expect(events.last.$1, 'biometry_info_received');
    expect(r()['access_granted'], true);
    await h('{"type":"web_app_biometry_update_token","data":{"token":"abc"}}');
    expect(r()['status'], 'updated');
    await h('{"type":"web_app_biometry_request_auth","data":{}}');
    expect(r()['status'], 'authorized');
    expect(r()['token'], 'abc');
  });

  testWidgets('biometrics refuse without permission or on a failed check', (
    tester,
  ) async {
    final events = <(String, Object?)>[];
    final h = await _page(tester, _Dev(_Bio(ok: false)), events);
    Map<String, Object?> r() => events.last.$2! as Map<String, Object?>;
    await h('{"type":"web_app_biometry_request_auth","data":{}}');
    expect(r()['status'], 'failed');
    await h('{"type":"web_app_biometry_update_token","data":{"token":"x"}}');
    expect(r()['status'], 'failed');
  });

  testWidgets('sensors stream while started, fail when unsupported', (
    tester,
  ) async {
    final events = <(String, Object?)>[];
    final dev = _Dev(_Bio());
    addTearDown(dev.close);
    final h = await _page(tester, dev, events);
    await h(
      '{"type":"web_app_start_accelerometer","data":{"refresh_rate":100}}',
    );
    expect(events.last.$1, 'accelerometer_started');
    dev.ctl.add([1.0, 2.0, 3.0]);
    await tester.pump();
    expect(events.last.$1, 'accelerometer_changed');
    expect((events.last.$2! as Map<String, Object?>)['z'], 3);
    await h('{"type":"web_app_stop_accelerometer"}');
    expect(events.last.$1, 'accelerometer_stopped');
    await h('{"type":"web_app_start_gyroscope","data":{}}');
    expect(events.last.$1, 'gyroscope_failed');
  });

  testWidgets('location: asks once per bot, then reports the position', (
    tester,
  ) async {
    final events = <(String, Object?)>[];
    final dev = _Dev(_Bio());
    final h = await _page(tester, dev, events);
    Map<String, Object?> r() => events.last.$2! as Map<String, Object?>;
    await h('{"type":"web_app_check_location"}');
    expect(r()['available'], true);
    expect(r()['access_requested'], false);
    unawaited(h('{"type":"web_app_request_location"}'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ask-allow')));
    await tester.pumpAndSettle();
    expect(events.last.$1, 'location_requested');
    expect(r()['latitude'], 23.8);
    await h('{"type":"web_app_request_location"}');
    expect(r()['available'], true);
    await h('{"type":"web_app_check_location"}');
    expect(r()['access_granted'], true);
    await h('{"type":"web_app_open_location_settings"}');
    expect(dev.settingsOpened, true);
    await h('{"type":"web_app_check_location"}');
    expect(r()['access_requested'], false);
  });

  testWidgets('location: refusing answers available false', (tester) async {
    final events = <(String, Object?)>[];
    final h = await _page(tester, _Dev(_Bio()), events);
    unawaited(h('{"type":"web_app_request_location"}'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ask-deny')));
    await tester.pumpAndSettle();
    expect((events.last.$2! as Map<String, Object?>)['available'], false);
  });

  testWidgets('phone and write access go through the gateway after consent', (
    tester,
  ) async {
    final events = <(String, Object?)>[];
    final g = FakeChatGateway()
      ..phoneShared = true
      ..botWriteAllowed = true;
    final h = await _page(tester, _Dev(_Bio()), events, gateway: g);
    Map<String, Object?> r() => events.last.$2! as Map<String, Object?>;
    unawaited(h('{"type":"web_app_request_phone"}'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ask-allow')));
    await tester.pumpAndSettle();
    expect(r()['status'], 'sent');
    expect(g.phoneRequests, [7]);
    unawaited(h('{"type":"web_app_request_write_access"}'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ask-deny')));
    await tester.pumpAndSettle();
    expect(events.last.$1, 'write_access_requested');
    expect(r()['status'], 'cancelled');
    unawaited(h('{"type":"web_app_request_write_access"}'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ask-allow')));
    await tester.pumpAndSettle();
    expect(r()['status'], 'allowed');
  });

  testWidgets('file download needs consent and https', (tester) async {
    final events = <(String, Object?)>[];
    final dev = _Dev(_Bio());
    final h = await _page(tester, dev, events);
    Map<String, Object?> r() => events.last.$2! as Map<String, Object?>;
    await h(
      '{"type":"web_app_request_file_download","data":{"url":"http://x.test/a.pdf","file_name":"a.pdf"}}',
    );
    expect(r()['status'], 'cancelled');
    unawaited(
      h(
        '{"type":"web_app_request_file_download","data":{"url":"https://x.test/a.pdf","file_name":"a.pdf"}}',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ask-allow')));
    await tester.pumpAndSettle();
    expect(r()['status'], 'downloading');
    expect(dev.downloads.single.$2, 'a.pdf');
    expect(dev.downloads.single.$3, false);
    expect(find.text('Saved to your Downloads folder.'), findsOneWidget);
  });

  testWidgets('share to story downloads the media and opens the story editor', (
    tester,
  ) async {
    final events = <(String, Object?)>[];
    final dev = _Dev(_Bio())..downloadResult = '/tmp/pic.jpg';
    final g = FakeChatGateway()..storiesAllowed = true;
    final h = await _page(tester, dev, events, gateway: g);
    unawaited(
      h(
        '{"type":"web_app_share_to_story","data":{"media_url":"https://x.test/p.png","text":"Hi","widget_link":{"url":"https://x.test/go","name":"Go"}}}',
      ),
    );
    await tester.pumpAndSettle();
    expect(dev.downloads.single.$3, true);
    expect(dev.downloads.single.$2, endsWith('.png'));
    await tester.tap(find.byKey(const Key('story-post')));
    await tester.pumpAndSettle();
    expect(g.postedStories.single.path, '/tmp/pic.jpg');
    expect(g.postedStories.single.caption, 'Hi');
    expect(g.postedLinks.single, 'https://x.test/go');
  });

  testWidgets('share to story is refused when stories are not allowed', (
    tester,
  ) async {
    final events = <(String, Object?)>[];
    final dev = _Dev(_Bio());
    final h = await _page(tester, dev, events, gateway: FakeChatGateway());
    await h(
      '{"type":"web_app_share_to_story","data":{"media_url":"https://x.test/p.png"}}',
    );
    await tester.pump();
    expect(dev.downloads, isEmpty);
    expect(
      find.text('Stories are not available for this account.'),
      findsOneWidget,
    );
  });

  testWidgets('closing behaviour asks before closing', (tester) async {
    final events = <(String, Object?)>[];
    final h = await _page(tester, _Dev(_Bio()), events);
    await h(
      '{"type":"web_app_setup_closing_behavior","data":{"need_confirmation":true}}',
    );
    await tester.tap(find.byKey(const Key('miniapp-close')));
    await tester.pumpAndSettle();
    expect(
      find.text('Changes may not be saved. Close anyway?'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('ask-deny')));
    await tester.pumpAndSettle();
    expect(find.byType(MiniAppPage), findsOneWidget);
  });

  testWidgets(
    'invoice: stars payment after confirming, cancel and unknown slug',
    (tester) async {
      final events = <(String, Object?)>[];
      final g = FakeChatGateway();
      final h = await _page(tester, _Dev(_Bio()), events, gateway: g);
      Map<String, Object?> r() => events.last.$2! as Map<String, Object?>;
      await h('{"type":"web_app_open_invoice","data":{"slug":"abc"}}');
      expect(events.last.$1, 'invoice_closed');
      expect(r()['status'], 'failed');
      g.slugOffer = const PaymentOffer(
        formId: '1',
        title: 'Hat',
        description: 'A hat',
        currency: 'XTR',
        total: 5,
        isStars: true,
      );
      unawaited(h('{"type":"web_app_open_invoice","data":{"slug":"abc"}}'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('invoice-cancel')));
      await tester.pumpAndSettle();
      expect(r()['status'], 'cancelled');
      unawaited(h('{"type":"web_app_open_invoice","data":{"slug":"abc"}}'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('invoice-pay')));
      await tester.pumpAndSettle();
      expect(r()['status'], 'paid');
      expect(g.slugPaid, ['abc']);
    },
  );

  testWidgets('prepared message goes to the chosen chat', (tester) async {
    final events = <(String, Object?)>[];
    final g = FakeChatGateway();
    final chat = summary(42, title: 'Ann');
    final h = await _page(
      tester,
      _Dev(_Bio()),
      events,
      gateway: g,
      pick: (_) async => chat,
    );
    Map<String, Object?> r() => events.last.$2! as Map<String, Object?>;
    await h('{"type":"web_app_send_prepared_message","data":{"id":"p1"}}');
    expect(events.last.$1, 'prepared_message_sent');
    expect(g.preparedSent.single, (7, 'p1', 42));
    g.preparedOk = false;
    await h('{"type":"web_app_send_prepared_message","data":{"id":"p2"}}');
    expect(r()['error'], 'MESSAGE_SEND_FAILED');
  });

  testWidgets('prepared message without a chat picker is unsupported', (
    tester,
  ) async {
    final events = <(String, Object?)>[];
    final h = await _page(tester, _Dev(_Bio()), events);
    await h('{"type":"web_app_send_prepared_message","data":{"id":"p1"}}');
    expect((events.last.$2! as Map<String, Object?>)['error'], 'UNSUPPORTED');
  });

  testWidgets('emoji status: access, set and failure', (tester) async {
    final events = <(String, Object?)>[];
    final g = FakeChatGateway();
    final h = await _page(tester, _Dev(_Bio()), events, gateway: g);
    Map<String, Object?> r() => events.last.$2! as Map<String, Object?>;
    unawaited(h('{"type":"web_app_request_emoji_status_access"}'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ask-allow')));
    await tester.pumpAndSettle();
    expect(r()['status'], 'allowed');
    expect(g.emojiAccess.single, (7, true));
    await h(
      '{"type":"web_app_set_emoji_status","data":{"custom_emoji_id":"abc"}}',
    );
    expect(r()['error'], 'SUGGESTED_EMOJI_INVALID');
    unawaited(
      h(
        '{"type":"web_app_set_emoji_status","data":{"custom_emoji_id":"123","duration":60}}',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ask-allow')));
    await tester.pumpAndSettle();
    expect(events.last.$1, 'emoji_status_set');
    expect(g.emojiSet.single, ('123', 60));
    g.emojiError = 'USER_DECLINED';
    unawaited(
      h('{"type":"web_app_set_emoji_status","data":{"custom_emoji_id":"123"}}'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ask-allow')));
    await tester.pumpAndSettle();
    expect(events.last.$1, 'emoji_status_failed');
  });

  testWidgets('fullscreen and orientation lock', (tester) async {
    final events = <(String, Object?)>[];
    final dev = _Dev(_Bio());
    final h = await _page(tester, dev, events);
    Map<String, Object?> r() => events.last.$2! as Map<String, Object?>;
    await h('{"type":"web_app_request_fullscreen"}');
    expect(r()['is_fullscreen'], true);
    expect(dev.fullscreen, true);
    await tester.pump();
    expect(find.byType(AppBar), findsNothing);
    await h('{"type":"web_app_request_fullscreen"}');
    expect(r()['error'], 'ALREADY_FULLSCREEN');
    await h('{"type":"web_app_exit_fullscreen"}');
    await tester.pump();
    expect(dev.fullscreen, false);
    expect(find.byType(AppBar), findsOneWidget);
    await h(
      '{"type":"web_app_toggle_orientation_lock","data":{"locked":true}}',
    );
    expect(dev.lockCalls, [true]);
    dev.canFull = false;
    await h('{"type":"web_app_request_fullscreen"}');
    expect(r()['error'], 'UNSUPPORTED');
  });

  testWidgets('settings button, home screen and keyboard-button data', (
    tester,
  ) async {
    final events = <(String, Object?)>[];
    final g = FakeChatGateway();
    final h = await _page(
      tester,
      _Dev(_Bio()),
      events,
      gateway: g,
      buttonText: 'Order',
    );
    await h(
      '{"type":"web_app_setup_settings_button","data":{"is_visible":true}}',
    );
    await tester.pump();
    expect(find.byKey(const Key('miniapp-settings')), findsOneWidget);
    await tester.tap(find.byKey(const Key('miniapp-settings')));
    await tester.pump();
    expect(events.last.$1, 'settings_button_pressed');
    await h('{"type":"web_app_check_home_screen"}');
    expect((events.last.$2! as Map<String, Object?>)['status'], 'unsupported');
    await h('{"type":"web_app_data_send","data":{"data":"{\\"a\\":1}"}}');
    expect(g.webAppData.single.$1, 7);
    expect(g.webAppData.single.$2, 'Order');
  });
}
