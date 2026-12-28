import 'package:cloudora/domain/security/security_gateway.dart';
import 'package:cloudora/features/security/proxy_page.dart';
import 'package:cloudora/integrations/telegram/tdlib_security_gateway.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/security_fakes.dart';

void main() {
  test('TDLib proxy objects are parsed, secrets are not read', () {
    final p = TdlibSecurityGateway.parseProxy({
      'id': 4,
      'server': 'p.example',
      'port': 443,
      'is_enabled': true,
      'type': {'@type': 'proxyTypeMtproto', 'secret': 'abc'},
    });
    expect(p.id, 4);
    expect(p.kind, ProxyKind.mtproto);
    expect(p.enabled, isTrue);
    expect(
      TdlibSecurityGateway.parseProxy({
        'type': {'@type': 'proxyTypeHttp'},
      }).kind,
      ProxyKind.http,
    );
    expect(TdlibSecurityGateway.parseProxy({}).kind, ProxyKind.socks5);
  });

  test('addProxy sends the right type and fields', () async {
    final sent = <Map<String, dynamic>>[];
    final g = TdlibSecurityGateway(
      request: (r, {Duration? timeout}) async {
        sent.add(r);
        return <String, dynamic>{};
      },
    );
    await g.addProxy(
      server: ' s.example ',
      port: 1080,
      kind: ProxyKind.socks5,
      username: 'u',
      password: 'p',
    );
    expect(sent.last['@type'], 'addProxy');
    expect(sent.last['server'], 's.example');
    expect(sent.last['enable'], true);
    expect((sent.last['type'] as Map)['@type'], 'proxyTypeSocks5');
    expect((sent.last['type'] as Map)['username'], 'u');
    await g.addProxy(
      server: 'm',
      port: 443,
      kind: ProxyKind.mtproto,
      secret: 'dd',
      enable: false,
    );
    expect((sent.last['type'] as Map)['secret'], 'dd');
    expect(sent.last['enable'], false);
    await g.enableProxy(3);
    expect(sent.last['proxy_id'], 3);
    await g.disableProxy();
    expect(sent.last['@type'], 'disableProxy');
    await g.removeProxy(3);
    expect(sent.last['@type'], 'removeProxy');
  });

  testWidgets('add, switch and remove a proxy', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final g = FakeSecurity();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ProxyPage(gateway: g),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('proxy-empty')), findsOneWidget);

    await tester.tap(find.byKey(const Key('proxy-add')));
    await tester.pumpAndSettle();
    final save = find.byKey(const Key('proxy-save'));
    expect(
      tester.widget<FilledButton>(save).onPressed,
      isNull,
      reason: 'needs server and port',
    );
    await tester.enterText(find.byKey(const Key('proxy-server')), 'a.example');
    await tester.enterText(find.byKey(const Key('proxy-port')), '99999');
    await tester.pump();
    expect(
      tester.widget<FilledButton>(save).onPressed,
      isNull,
      reason: 'port out of range',
    );
    await tester.enterText(find.byKey(const Key('proxy-port')), '1080');
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(g.calls.last, 'addProxy:a.example:1080:socks5:true');
    expect(find.text('a.example:1080'), findsOneWidget);
    expect(find.textContaining('In use'), findsOneWidget);

    await tester.tap(find.byKey(const Key('proxy-1')));
    await tester.pumpAndSettle();
    expect(g.calls.last, 'disableProxy');
    expect(find.textContaining('In use'), findsNothing);

    await tester.tap(find.byKey(const Key('proxy-remove-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('proxy-empty')), findsOneWidget);
  });
}
