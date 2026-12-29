import 'package:cloudora/domain/calls/call_models.dart';
import 'package:cloudora/features/calls/call_controller.dart';
import 'package:cloudora/features/calls/call_host.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_call.dart';

void main() {
  Future<(CallController, FakeCallGateway, FakeCallPlatform)> pump(
    WidgetTester tester,
  ) async {
    final gateway = FakeCallGateway();
    final platform = FakeCallPlatform();
    final c = CallController(
      gateway: gateway,
      engine: FakeCallEngine(),
      platform: platform,
      endedLinger: const Duration(seconds: 5),
    );
    addTearDown(() async {
      c.dispose();
      await gateway.controller.close();
    });
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CallHost(
          controller: c,
          child: const Scaffold(body: Text('app')),
        ),
      ),
    );
    return (c, gateway, platform);
  }

  testWidgets('no call: only the app is shown', (tester) async {
    await pump(tester);
    expect(find.text('app'), findsOneWidget);
    expect(find.byKey(const Key('call-screen')), findsNothing);
  });

  testWidgets('incoming call shows name and answer / decline', (tester) async {
    final (c, gateway, _) = await pump(tester);
    gateway.emit(
      const CallUpdated(
        CallInfo(
          id: 1,
          userId: 5,
          isOutgoing: false,
          phase: CallPhase.ringingIn,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('call-screen')), findsOneWidget);
    expect(find.text('Rahim'), findsOneWidget);
    expect(find.text('Incoming call'), findsOneWidget);
    await tester.tap(find.byKey(const Key('call-decline')));
    await tester.pump();
    await tester.pump();
    expect(gateway.discarded.single.id, 1);
    expect(c.call!.phase, CallPhase.ended);
    expect(find.text('Call declined'), findsOneWidget);
    await tester.tap(find.byKey(const Key('call-close')));
    await tester.pump();
    expect(find.byKey(const Key('call-screen')), findsNothing);
  });

  testWidgets('outgoing call has hang up; notices can be closed', (
    tester,
  ) async {
    final (c, gateway, platform) = await pump(tester);
    platform.micAllowed = false;
    await c.start(5);
    await tester.pump();
    expect(find.byKey(const Key('call-notice')), findsOneWidget);
    await tester.tap(find.byKey(const Key('call-notice-close')));
    await tester.pump();
    expect(find.byKey(const Key('call-notice')), findsNothing);

    platform.micAllowed = true;
    await c.start(5);
    await tester.pump();
    expect(find.text('Calling…'), findsOneWidget);
    await tester.tap(find.byKey(const Key('call-hangup')));
    await tester.pump();
    await tester.pump();
    expect(gateway.discarded, isNotEmpty);
    await tester.pump(const Duration(seconds: 6));
  });
}
