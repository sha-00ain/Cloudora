import 'dart:convert';

import 'package:cloudora/data/io/account_paths.dart';
import 'package:cloudora/domain/accounts/accounts_controller.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemStore implements AccountStore {
  String? data;
  @override
  Future<String?> read() async => data;
  @override
  Future<void> write(String json) async => data = json;
}

void main() {
  late _MemStore store;
  late List<String> wiped;
  late AccountsController c;
  var t = 0;

  setUp(() {
    store = _MemStore();
    wiped = [];
    t = 100;
    c = AccountsController(
      store: store,
      wipe: (id) async => wiped.add(id),
      clockMillis: () => t++,
    );
  });

  test('starts with the legacy main account', () async {
    await c.load();
    expect(c.accounts.map((a) => a.id), ['main']);
    expect(c.activeId, 'main');
    expect(c.isAddingNew, isFalse);
  });

  test(
    'unread count is remembered per account and survives a reload',
    () async {
      await c.load();
      await c.rememberUnread(7);
      expect(c.active.unread, 7);
      final c2 = AccountsController(store: store, wipe: (id) async {});
      await c2.load();
      expect(c2.accounts.single.unread, 7);
    },
  );

  test('add, sign in, switch back and forth', () async {
    await c.load();
    final id = await c.addAccount();
    expect(id, 'a100');
    expect(c.activeId, 'a100');
    expect(c.isAddingNew, isTrue);

    await c.rememberActive(label: 'Rafi', phone: '+880');
    expect(c.isAddingNew, isFalse);
    expect(c.active.label, 'Rafi');

    await c.switchTo('main');
    expect(c.activeId, 'main');
    expect(wiped, isEmpty);
    expect(jsonDecode(store.data!)['active'], 'main');
  });

  test('cancelAdd discards the unfinished account', () async {
    await c.load();
    await c.addAccount();
    await c.cancelAdd();
    expect(c.accounts.map((a) => a.id), ['main']);
    expect(c.activeId, 'main');
    expect(wiped, ['a100']);
  });

  test('limit of accounts', () async {
    await c.load();
    for (var i = 1; i < AccountsController.maxAccounts; i++) {
      expect(await c.addAccount(), isNotNull);
      await c.rememberActive(label: 'A$i');
    }
    expect(c.canAdd, isFalse);
    expect(await c.addAccount(), isNull);
  });

  test('sign-out moves to the next account, or keeps a fresh slot', () async {
    await c.load();
    await c.addAccount();
    await c.rememberActive(label: 'B');
    expect(await c.accountSignedOut(), isTrue);
    expect(c.accounts.map((a) => a.id), ['main']);
    expect(c.activeId, 'main');

    expect(await c.accountSignedOut(), isFalse);
    expect(c.active.authorized, isFalse);
  });

  test('an unfinished add left in the file is pruned on load', () async {
    store.data = jsonEncode({
      'active': 'main',
      'accounts': [
        {'id': 'main', 'authorized': true, 'label': 'A'},
        {'id': 'a1', 'authorized': false},
      ],
    });
    await c.load();
    expect(c.accounts.map((a) => a.id), ['main']);
    expect(wiped, ['a1']);
  });

  test('AccountPaths: main keeps the legacy folders', () {
    final main = AccountPaths.forAccount('/s', 'main');
    expect(main.tdlibRoot, '/s/tdlib');
    expect(main.indexDir, '/s/index');
    final other = AccountPaths.forAccount('/s', 'a1');
    expect(other.tdlibRoot, '/s/accounts/a1/tdlib');
  });
}
