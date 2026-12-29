import 'package:cloudora/domain/privacy/privacy_gateway.dart';
import 'package:cloudora/features/privacy/privacy_page.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePrivacy implements PrivacyGateway {
  final values = {
    for (final k in PrivacyKey.values) k: PrivacyAudience.everybody,
  };
  bool failWrites = false;
  int reads = 0;

  @override
  Future<PrivacyAudience> read(PrivacyKey key) async {
    reads++;
    return values[key]!;
  }

  @override
  Future<void> write(PrivacyKey key, PrivacyAudience audience) async {
    if (failWrites) throw StateError('refused');
    values[key] = audience;
  }
}

Widget _app(PrivacyGateway g) => MaterialApp(
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  home: PrivacyPage(gateway: g),
);

void main() {
  testWidgets('shows values and saves a change', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final g = _FakePrivacy();
    await tester.pumpWidget(_app(g));
    await tester.pumpAndSettle();
    expect(find.text('Everybody'), findsNWidgets(PrivacyKey.values.length));

    await tester.tap(find.byKey(const Key('privacy-lastSeen')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('privacy-choice-nobody')));
    await tester.pumpAndSettle();

    expect(g.values[PrivacyKey.lastSeen], PrivacyAudience.nobody);
    expect(find.text('Nobody'), findsOneWidget);
  });

  testWidgets('rolls back and warns when Telegram refuses', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final g = _FakePrivacy()..failWrites = true;
    await tester.pumpWidget(_app(g));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('privacy-calls')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('privacy-choice-contacts')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('privacy-save-failed')), findsOneWidget);
    expect(find.text('My contacts'), findsNothing);
  });
}
