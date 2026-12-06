import 'package:cloudora/domain/profile/profile_gateway.dart';
import 'package:cloudora/features/profile/edit_profile_page.dart';
import 'package:cloudora/features/profile/profile_controller.dart';
import 'package:cloudora/integrations/telegram/td_transport.dart';
import 'package:cloudora/integrations/telegram/tdlib_profile_gateway.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeProfile implements ProfileGateway {
  ProfileDetails d = const ProfileDetails(
    firstName: 'Ada',
    lastName: 'L',
    username: 'ada',
    phone: '+1',
    bio: 'hi',
  );
  final calls = <String>[];
  ProfileError? failWith;
  int ttl = 365;

  void _maybeFail() {
    final f = failWith;
    if (f != null) throw ProfileException(f);
  }

  @override
  Future<ProfileDetails> load() async => d;
  @override
  Future<void> setName(String f, String l) async {
    _maybeFail();
    calls.add('name:$f|$l');
    d = ProfileDetails(
      firstName: f,
      lastName: l,
      username: d.username,
      phone: d.phone,
      bio: d.bio,
    );
  }

  @override
  Future<void> setBio(String b) async {
    _maybeFail();
    calls.add('bio:$b');
    d = ProfileDetails(
      firstName: d.firstName,
      lastName: d.lastName,
      username: d.username,
      phone: d.phone,
      bio: b,
    );
  }

  @override
  Future<void> setUsername(String u) async {
    _maybeFail();
    calls.add('user:$u');
    d = ProfileDetails(
      firstName: d.firstName,
      lastName: d.lastName,
      username: u,
      phone: d.phone,
      bio: d.bio,
    );
  }

  @override
  Future<void> setPhoto(String path) async {
    _maybeFail();
    calls.add('photo:$path');
  }

  @override
  Future<int> accountTtlDays() async => ttl;
  @override
  Future<void> setAccountTtlDays(int days) async => ttl = days;
}

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

/// Pushes the page like the real app does, so `pop` has somewhere to go.
Future<void> _openEdit(WidgetTester tester, ProfileController c) async {
  await tester.pumpWidget(
    _app(
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            key: const Key('open'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => EditProfilePage(controller: c),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const Key('open')));
  await tester.pumpAndSettle();
}

void main() {
  group('ProfileController', () {
    test('saves only the changed fields and refreshes', () async {
      final g = FakeProfile();
      var changed = 0;
      final c = ProfileController(g, onChanged: () async => changed++);
      await c.load();
      final r = await c.save(
        firstName: 'Ada',
        lastName: 'L',
        bio: 'new bio',
        username: '@ada',
      );
      expect(r, isNull);
      expect(g.calls, ['bio:new bio']);
      expect(c.details.bio, 'new bio');
      expect(changed, 1);
    });

    test(
      'reports Telegram refusing a username and keeps earlier saves',
      () async {
        final g = FakeProfile();
        final c = ProfileController(g);
        await c.load();
        final r1 = await c.save(
          firstName: 'Bob',
          lastName: '',
          bio: 'hi',
          username: 'ada',
        );
        expect(r1, isNull);
        g.failWith = ProfileError.usernameTaken;
        final r2 = await c.save(
          firstName: 'Bob',
          lastName: '',
          bio: 'hi',
          username: 'taken',
        );
        expect(r2, ProfileError.usernameTaken);
        expect(c.details.firstName, 'Bob');
        expect(c.saving, isFalse);
      },
    );

    test('changePhoto', () async {
      final g = FakeProfile();
      final c = ProfileController(g);
      expect(await c.changePhoto('/p.jpg'), isNull);
      expect(g.calls, ['photo:/p.jpg']);
      g.failWith = ProfileError.photoInvalid;
      expect(await c.changePhoto('/x'), ProfileError.photoInvalid);
    });
  });

  testWidgets('edit page saves and shows a refusal', (tester) async {
    final g = FakeProfile();
    final c = ProfileController(g);
    await c.load();
    await _openEdit(tester, c);

    await tester.enterText(find.byKey(const Key('profile-bio')), 'changed');
    await tester.tap(find.byKey(const Key('profile-save')));
    await tester.pumpAndSettle();
    expect(g.calls, ['bio:changed']);

    // Second page instance: refusal is displayed.
    final g2 = FakeProfile()..failWith = ProfileError.usernameTaken;
    final c2 = ProfileController(g2);
    await c2.load();
    await _openEdit(tester, c2);
    await tester.enterText(find.byKey(const Key('profile-username')), 'other');
    await tester.tap(find.byKey(const Key('profile-save')));
    await tester.pumpAndSettle();
    expect(find.text('This username is already taken.'), findsOneWidget);
  });

  group('TdlibProfileGateway', () {
    test('error mapping and bio parsing', () {
      expect(
        TdlibProfileGateway.mapProfileError('USERNAME_OCCUPIED'),
        ProfileError.usernameTaken,
      );
      expect(
        TdlibProfileGateway.mapProfileError('USERNAME_INVALID'),
        ProfileError.usernameInvalid,
      );
      expect(
        TdlibProfileGateway.mapProfileError('FIRSTNAME_INVALID'),
        ProfileError.nameInvalid,
      );
      expect(
        TdlibProfileGateway.mapProfileError('ABOUT_TOO_LONG'),
        ProfileError.bioInvalid,
      );
      expect(TdlibProfileGateway.mapProfileError('x'), ProfileError.unknown);
      expect(TdlibProfileGateway.bioText({'text': 'a'}), 'a');
      expect(TdlibProfileGateway.bioText('b'), 'b');
      expect(TdlibProfileGateway.bioText(null), '');
    });

    test('load and edits use the expected requests', () async {
      final sent = <Map<String, dynamic>>[];
      final gw = TdlibProfileGateway(
        request: (req, {timeout = const Duration(seconds: 30)}) async {
          sent.add(req);
          switch (req['@type']) {
            case 'getMe':
              return {
                'id': 7,
                'first_name': 'Ada',
                'last_name': 'L',
                'phone_number': '8801',
                'usernames': {
                  'active_usernames': ['ada'],
                },
              };
            case 'getUserFullInfo':
              return {
                'bio': {'text': 'hello'},
              };
            case 'setUsername':
              throw const TdError(400, 'USERNAME_OCCUPIED');
            default:
              return {'@type': 'ok'};
          }
        },
      );
      final d = await gw.load();
      expect(d.displayName, 'Ada L');
      expect(d.phone, '+8801');
      expect(d.username, 'ada');
      expect(d.bio, 'hello');

      await gw.setPhoto('/a.jpg');
      final photo = sent.last;
      expect(photo['@type'], 'setProfilePhoto');
      expect(((photo['photo'] as Map)['photo'] as Map)['path'], '/a.jpg');
      await expectLater(
        gw.setUsername('x'),
        throwsA(
          isA<ProfileException>().having(
            (e) => e.kind,
            'kind',
            ProfileError.usernameTaken,
          ),
        ),
      );
    });
  });
}
