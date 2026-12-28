import 'dart:async';

import 'package:cloudora/domain/chat/chat_gateway.dart';
import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/integrations/telegram/tdlib_chat_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<Map<String, dynamic>> sent;
  late StreamController<Map<String, dynamic>> updates;
  late TdlibChatGateway g;
  late Map<String, Map<String, dynamic>> replies;

  setUp(() {
    sent = [];
    replies = {};
    updates = StreamController<Map<String, dynamic>>.broadcast();
    g = TdlibChatGateway(
      request: (r, {Duration? timeout}) async {
        sent.add(r);
        return replies[r['@type']] ?? <String, dynamic>{'@type': 'ok'};
      },
      updates: updates.stream,
      storageChatId: () async => null,
      retryDelay: Duration.zero,
    );
  });
  tearDown(() async {
    await g.dispose();
    await updates.close();
  });

  Map<String, dynamic> last() => sent.last;

  test('forward sends from_chat_id and the target chat', () async {
    await g.forward(1, [5, 6], 2);
    expect(last()['@type'], 'forwardMessages');
    expect(last()['chat_id'], 2);
    expect(last()['from_chat_id'], 1);
    expect(last()['message_ids'], [5, 6]);
  });

  test('pin and unpin a message', () async {
    await g.setMessagePinned(1, 5, true);
    expect(last()['@type'], 'pinChatMessage');
    expect(last()['only_for_self'], false);
    await g.setMessagePinned(1, 5, false);
    expect(last()['@type'], 'unpinChatMessage');
  });

  test('reactions use the emoji reaction type', () async {
    await g.react(1, 5, '👍', add: true);
    expect(last()['@type'], 'addMessageReaction');
    expect(last()['reaction_type'], {
      '@type': 'reactionTypeEmoji',
      'emoji': '👍',
    });
    await g.react(1, 5, '👍', add: false);
    expect(last()['@type'], 'removeMessageReaction');
  });

  test('archive and unarchive pick the chat list', () async {
    await g.setArchived(1, true);
    expect(last()['@type'], 'addChatToList');
    expect((last()['chat_list'] as Map)['@type'], 'chatListArchive');
    await g.setArchived(1, false);
    expect((last()['chat_list'] as Map)['@type'], 'chatListMain');
  });

  test('mark unread, clear history, auto-delete', () async {
    await g.markUnread(1, true);
    expect(last()['@type'], 'toggleChatIsMarkedAsUnread');
    expect(last()['is_marked_as_unread'], true);
    await g.clearHistory(1, forEveryone: true);
    expect(last()['@type'], 'deleteChatHistory');
    expect(last()['remove_from_chat_list'], false);
    expect(last()['revoke'], true);
    await g.setAutoDelete(1, const Duration(days: 1));
    expect(last()['message_auto_delete_time'], 86400);
    await g.setAutoDelete(1, null);
    expect(last()['message_auto_delete_time'], 0);
  });

  test('a draft is sent as inputMessageText, empty removes it', () async {
    await g.setDraft(1, 'hello');
    expect(last()['@type'], 'setChatDraftMessage');
    final d = last()['draft_message'] as Map;
    expect(((d['input_message_text'] as Map)['text'] as Map)['text'], 'hello');
    await g.setDraft(1, '   ');
    expect(last()['draft_message'], isNull);
  });

  test(
    'search filters map to TDLib filters; an empty query needs one',
    () async {
      expect(await g.search(1, ''), isEmpty);
      expect(sent, isEmpty);
      replies['searchChatMessages'] = {'messages': <dynamic>[]};
      await g.search(1, '', filter: MessageFilter.photos);
      expect((last()['filter'] as Map)['@type'], 'searchMessagesFilterPhoto');
      expect(
        TdlibChatGateway.searchFilterType(MessageFilter.links),
        'searchMessagesFilterUrl',
      );
      expect(
        TdlibChatGateway.searchFilterType(MessageFilter.files),
        'searchMessagesFilterDocument',
      );
      expect(
        TdlibChatGateway.searchFilterType(MessageFilter.all),
        'searchMessagesFilterEmpty',
      );
    },
  );

  test('a reaction update fetches the message and emits a change', () async {
    replies['getMessage'] = {
      'id': 5,
      'chat_id': 1,
      'content': {
        '@type': 'messageText',
        'text': {'text': 'x'},
      },
      'interaction_info': {
        'reactions': {
          'reactions': [
            {
              'type': {'@type': 'reactionTypeEmoji', 'emoji': '👍'},
              'total_count': 1,
            },
          ],
        },
      },
      'sender_id': {'@type': 'messageSenderUser', 'user_id': 3},
    };
    replies['getUser'] = {'first_name': 'Ann', 'last_name': ''};
    final first = g.events.firstWhere((e) => e is MessageChanged);
    updates.add({
      '@type': 'updateMessageInteractionInfo',
      'chat_id': 1,
      'message_id': 5,
    });
    final e = await first.timeout(const Duration(seconds: 2)) as MessageChanged;
    expect(e.message.reactions.single.emoji, '👍');
  });
}
