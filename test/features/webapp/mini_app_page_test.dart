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
  @override
  final secrets = _MemSecrets();
  @override
  BiometricAuth get biometrics => bio;
  @override
  Stream<List<double>>? accelerometer(Duration every) => ctl.stream;
  @override
  Stream<List<double>>? gyroscope(Duration every) => null;
  @override
  Stream<List<double>>? orientation(Duration every) => null;
}

Future<dynamic> _page(
  WidgetTester tester,
  _Dev dev,
  List<(String, Object?)> events,
) async {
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
        gateway: FakeChatGateway(),
        botId: 7,
        theme: const {'text_color': 0xFFFFFF},
        device: dev,
        onEvent: (t, d) => events.add((t, d)),
      ),
    ),
  );
  return tester.state(find.byType(MiniAppPage));
}

void advancedTests() {
  testWidgets('popup shows the buttons and reports the one pressed', (
    tester,
  ) async {
    final events = <(String, Object?)>[];
    final dyn = await _page(tester, _Dev(_Bio()), events);
    unawaited(
      dyn.handleMessage(
        '{"type":"web_app_open_popup","data":{"title":"Sure?","message":"Delete it?","buttons":[{"id":"y","type":"destructive","text":"Delete"},{"id":"n","type":"cancel"}]}}',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Delete it?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('popup-button-0')));
    await tester.pumpAndSettle();
    expect(events.last.$1, 'popup_closed');
    expect((events.last.$2 as Map)['button_id'], 'y');
  });

  testWidgets('cloud storage saves, reads, lists and deletes', (tester) async {
    final events = <(String, Object?)>[];
    final dev = _Dev(_Bio());
    final dyn = await _page(tester, dev, events);
    Map r() => events.last.$2 as Map;
    await dyn.handleMessage(
      '{"type":"web_app_invoke_custom_method","data":{"req_id":"1","method":"saveStorageValue","params":{"key":"a","value":"hello"}}}',
    );
    expect(r()['result'], true);
    await dyn.handleMessage(
      '{"type":"web_app_invoke_custom_method","data":{"req_id":"2","method":"getStorageValues","params":{"keys":["a","b"]}}}',
    );
    expect(r()['result'], {'a': 'hello', 'b': ''});
    await dyn.handleMessage(
      '{"type":"web_app_invoke_custom_method","data":{"req_id":"3","method":"getStorageKeys","params":{}}}',
    );
    expect(r()['result'], ['a']);
    await dyn.handleMessage(
      '{"type":"web_app_invoke_custom_method","data":{"req_id":"4","method":"saveStorageValue","params":{"key":"bad key","value":"x"}}}',
    );
    expect(r()['error'], 'KEY_INVALID');
    await dyn.handleMessage(
      '{"type":"web_app_invoke_custom_method","data":{"req_id":"5","method":"deleteStorageValues","params":{"keys":["a"]}}}',
    );
    await dyn.handleMessage(
      '{"type":"web_app_invoke_custom_method","data":{"req_id":"6","method":"getStorageKeys","params":{}}}',
    );
    expect(r()['result'], <String>[]);
    expect(dev.secrets.map.keys, contains('miniapp.storage.7'));
  });

  testWidgets('biometrics: ask once, authorise, keep a token', (tester) async {
    final events = <(String, Object?)>[];
    final dyn = await _page(tester, _Dev(_Bio()), events);
    Map r() => events.last.$2 as Map;
    await dyn.handleMessage('{"type":"web_app_biometry_get_info"}');
    expect(r()['available'], true);
    expect(r()['access_granted'], false);
    unawaited(
      dyn.handleMessage(
        '{"type":"web_app_biometry_request_access","data":{"reason":"login"}}',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bio-allow')));
    await tester.pumpAndSettle();
    expect(events.last.$1, 'biometry_info_received');
    expect(r()['access_granted'], true);
    await dyn.handleMessage(
      '{"type":"web_app_biometry_update_token","data":{"token":"abc"}}',
    );
    expect(r()['status'], 'updated');
    await dyn.handleMessage(
      '{"type":"web_app_biometry_request_auth","data":{}}',
    );
    expect(r()['status'], 'authorized');
    expect(r()['token'], 'abc');
  });

  testWidgets('biometrics refuse without permission or on a failed check', (
    tester,
  ) async {
    final events = <(String, Object?)>[];
    final dyn = await _page(tester, _Dev(_Bio(ok: false)), events);
    Map r() => events.last.$2 as Map;
    await dyn.handleMessage(
      '{"type":"web_app_biometry_request_auth","data":{}}',
    );
    expect(r()['status'], 'failed');
    await dyn.handleMessage(
      '{"type":"web_app_biometry_update_token","data":{"token":"x"}}',
    );
    expect(r()['status'], 'failed');
  });

  testWidgets('sensors stream while started, fail when unsupported', (
    tester,
  ) async {
    final events = <(String, Object?)>[];
    final dev = _Dev(_Bio());
    final dyn = await _page(tester, dev, events);
    await dyn.handleMessage(
      '{"type":"web_app_start_accelerometer","data":{"refresh_rate":100}}',
    );
    expect(events.last.$1, 'accelerometer_started');
    dev.ctl.add([1.0, 2.0, 3.0]);
    await tester.pump();
    expect(events.last.$1, 'accelerometer_changed');
    expect((events.last.$2 as Map)['z'], 3);
    await dyn.handleMessage('{"type":"web_app_stop_accelerometer"}');
    expect(events.last.$1, 'accelerometer_stopped');
    await dyn.handleMessage('{"type":"web_app_start_gyroscope","data":{}}');
    expect(events.last.$1, 'gyroscope_failed');
  });
}
