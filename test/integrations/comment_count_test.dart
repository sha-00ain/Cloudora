import 'package:cloudora/integrations/telegram/tdlib_chat_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> post(Map<String, dynamic>? info) => {
    '@type': 'message',
    'id': 5,
    'chat_id': 9,
    'date': 1,
    'content': {
      '@type': 'messageText',
      'text': {'text': 'hi'},
    },
    'interaction_info': ?info,
  };

  test('channel post reply count becomes commentCount', () {
    final m = mapMessage(
      post({
        'reply_info': {'reply_count': 12},
      }),
      senderName: '',
    );
    expect(m!.commentCount, 12);
  });

  test('no reply info means no comments', () {
    expect(mapMessage(post(null), senderName: '')!.commentCount, 0);
  });
}
