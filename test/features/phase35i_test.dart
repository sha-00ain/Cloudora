import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/chat/admin_rights_dialog.dart';
import 'package:cloudora/features/settings/settings_controller.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('preferences keep bool, int and text values and reset by prefix', () {
    final s = SettingsController();
    expect(s.flag('chat.sendEnter'), isFalse);
    expect(s.number('chat.corners', fallback: 12), 12);
    s
      ..setPref('chat.sendEnter', true)
      ..setPref('chat.corners', 20)
      ..setPref('tr.lang', 'bn')
      ..setPref('notif.badge', false);
    expect(s.flag('chat.sendEnter'), isTrue);
    expect(s.number('chat.corners'), 20);
    expect(s.text('tr.lang'), 'bn');
    s.resetPrefs('notif.');
    expect(s.flag('notif.badge', fallback: true), isTrue);
    expect(s.number('chat.corners'), 20);
    s.dispose();
  });

  test('vault hides and shows Drive files and Gallery items separately', () {
    final s = SettingsController();
    s
      ..vaultHideDrive(['a', 'b'])
      ..vaultHideGallery(['k1'])
      ..vaultShowDrive(['a']);
    expect(s.vaultDrive, {'b'});
    expect(s.vaultGallery, {'k1'});
    s.vaultShowGallery(['k1']);
    expect(s.vaultGallery, isEmpty);
    s.dispose();
  });

  test('admin rights copy only the changed field', () {
    const r = AdminRights();
    final c = r.copyWith(pinMessages: false, title: 'Boss');
    expect(c.pinMessages, isFalse);
    expect(c.deleteMessages, r.deleteMessages);
    expect(c.title, 'Boss');
  });

  testWidgets('admin rights dialog returns the edited rights', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    AdminRights? result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            key: const Key('open'),
            onPressed: () async =>
                result = await editAdminRights(context, const AdminRights()),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('admin-pin')));
    await tester.enterText(find.byKey(const Key('admin-title')), 'Mod');
    await tester.tap(find.byKey(const Key('admin-save')));
    await tester.pumpAndSettle();
    expect(result?.pinMessages, isFalse);
    expect(result?.title, 'Mod');
  });
}
