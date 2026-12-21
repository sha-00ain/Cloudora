import 'package:cloudora/domain/index/import_sources.dart';
import 'package:cloudora/integrations/telegram/tdlib_import_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('chat types map to import kinds', () {
    expect(
      importKindOf({'@type': 'chatTypePrivate', 'user_id': 5}, 5),
      ImportKind.savedMessages,
    );
    expect(
      importKindOf({'@type': 'chatTypePrivate', 'user_id': 6}, 5),
      ImportKind.person,
    );
    expect(importKindOf({'@type': 'chatTypeBasicGroup'}, 5), ImportKind.group);
    expect(
      importKindOf({'@type': 'chatTypeSupergroup', 'is_channel': true}, 5),
      ImportKind.channel,
    );
    expect(
      importKindOf({'@type': 'chatTypeSupergroup', 'is_channel': false}, 5),
      ImportKind.group,
    );
  });

  test('secret chats and unknown types cannot be imported', () {
    expect(importKindOf({'@type': 'chatTypeSecret'}, 5), isNull);
    expect(importKindOf(null, 5), isNull);
  });

  test('a source survives a JSON round trip; broken entries are dropped', () {
    const s = ImportSource(chatId: -9, title: 'X', kind: ImportKind.group);
    final back = ImportSource.fromJson(s.toJson())!;
    expect((back.chatId, back.title, back.kind), (-9, 'X', ImportKind.group));
    expect(ImportSource.fromJson({'chat': 'x'}), isNull);
    expect(ImportSource.fromJson(3), isNull);
  });
}
