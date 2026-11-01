import 'dart:convert';
import 'dart:math';

import 'package:cloudora/integrations/telegram/session_key_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

void main() {
  test(
    'creates a 32-byte base64 key on first use and reuses it afterwards',
    () async {
      final store = InMemorySecretStore();
      final keys = SessionKeyStore(store);

      final first = await keys.getOrCreateDatabaseKey();
      expect(first.freshlyCreated, isTrue);
      expect(base64Decode(first.base64Value), hasLength(32));

      final second = await keys.getOrCreateDatabaseKey();
      expect(second.freshlyCreated, isFalse);
      expect(second.base64Value, first.base64Value);
    },
  );

  test('different installs get different keys', () async {
    final a = await SessionKeyStore(
      InMemorySecretStore(),
      random: Random(1),
    ).getOrCreateDatabaseKey();
    final b = await SessionKeyStore(
      InMemorySecretStore(),
      random: Random(2),
    ).getOrCreateDatabaseKey();
    expect(a.base64Value, isNot(b.base64Value));
  });

  test(
    'deleteAll removes the key so a new one is generated next time',
    () async {
      final store = InMemorySecretStore();
      final keys = SessionKeyStore(store);
      final first = await keys.getOrCreateDatabaseKey();

      await keys.deleteAll();
      expect(store.values, isEmpty);

      final next = await keys.getOrCreateDatabaseKey();
      expect(next.freshlyCreated, isTrue);
      expect(next.base64Value, isNot(first.base64Value));
    },
  );

  test('an empty stored value is treated as missing', () async {
    final store = InMemorySecretStore()
      ..values['cloudora.tdlib.db_key.v1'] = '';
    final key = await SessionKeyStore(store).getOrCreateDatabaseKey();
    expect(key.freshlyCreated, isTrue);
  });
}
