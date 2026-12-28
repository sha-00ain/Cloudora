import 'package:cloudora/domain/sharing/share_models.dart';
import 'package:cloudora/integrations/telegram/td_transport.dart';
import 'package:cloudora/integrations/telegram/tdlib_share_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final requests = <Map<String, dynamic>>[];
  setUp(requests.clear);

  Map<String, dynamic> chat(int id, String title, Map<String, dynamic> type) =>
      {'id': id, 'title': title, 'type': type};

  final chats = <int, Map<String, dynamic>>{
    -100: chat(-100, 'Cloudora', {
      '@type': 'chatTypeSupergroup',
      'is_channel': true,
    }),
    11: chat(11, 'Alice', {'@type': 'chatTypePrivate', 'user_id': 11}),
    99: chat(99, 'Me', {'@type': 'chatTypePrivate', 'user_id': 99}),
    -200: chat(-200, 'Family', {'@type': 'chatTypeBasicGroup'}),
    -300: chat(-300, 'Devs', {
      '@type': 'chatTypeSupergroup',
      'is_channel': false,
    }),
    -400: chat(-400, 'News', {
      '@type': 'chatTypeSupergroup',
      'is_channel': true,
    }),
    55: chat(55, 'Secret', {'@type': 'chatTypeSecret'}),
  };

  Future<Map<String, dynamic>> td(
    Map<String, dynamic> r, {
    Duration? timeout,
  }) async {
    requests.add(r);
    switch (r['@type']) {
      case 'getMe':
        return {'id': 99};
      case 'loadChats':
        throw const TdError(404, 'Not Found');
      case 'getChats':
        final main = (r['chat_list'] as Map)['@type'] == 'chatListMain';
        return {
          'chat_ids': main ? [-100, 11, 99, -200, 55] : [-300, -400],
        };
      case 'getChat':
        return chats[r['chat_id']]!;
      case 'forwardMessages':
        return {
          'messages': [
            {'id': 1},
          ],
        };
    }
    throw StateError('unexpected ${r['@type']}');
  }

  test(
    'lists people, groups and Saved Messages; hides the storage chat, channels and secret chats',
    () async {
      final gw = TdlibShareGateway(td, () async => -100);
      final targets = await gw.targets();
      expect(targets.map((t) => (t.title, t.kind)), [
        ('Alice', ShareKind.person),
        ('Me', ShareKind.savedMessages),
        ('Family', ShareKind.group),
        ('Devs', ShareKind.group),
      ]);
    },
  );

  test('forwards as copies without the caption', () async {
    final gw = TdlibShareGateway(td, () async => -100);
    await gw.forward(fromChatId: -100, messageIds: [3, 4], toChatId: 11);
    final r = requests.singleWhere((r) => r['@type'] == 'forwardMessages');
    expect(r['chat_id'], 11);
    expect(r['from_chat_id'], -100);
    expect(r['message_ids'], [3, 4]);
    expect(r['send_copy'], true);
    expect(r['remove_caption'], true);
  });

  test('a response with no sent message counts as a failure', () async {
    Future<Map<String, dynamic>> none(
      Map<String, dynamic> r, {
      Duration? timeout,
    }) async => {
      'messages': [null],
    };
    final gw = TdlibShareGateway(none, () async => -100);
    expect(
      gw.forward(fromChatId: -100, messageIds: [1], toChatId: 11),
      throwsA(isA<TdError>()),
    );
  });
}
