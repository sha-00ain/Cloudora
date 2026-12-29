import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/integrations/telegram/tdlib_chat_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formatting, edit mark, forward origin and link card are mapped', () {
    final m = mapMessage(
      <String, dynamic>{
        'id': 1,
        'chat_id': 2,
        'date': 100,
        'is_outgoing': false,
        'edit_date': 5,
        'content': <String, dynamic>{
          '@type': 'messageText',
          'text': <String, dynamic>{
            'text': 'hi https://a.b',
            'entities': [
              <String, dynamic>{
                'offset': 0,
                'length': 2,
                'type': <String, dynamic>{'@type': 'textEntityTypeBold'},
              },
              <String, dynamic>{
                'offset': 3,
                'length': 11,
                'type': <String, dynamic>{'@type': 'textEntityTypeUrl'},
              },
              <String, dynamic>{
                'offset': 0,
                'length': 0,
                'type': <String, dynamic>{'@type': 'textEntityTypeBold'},
              },
              <String, dynamic>{
                'offset': 0,
                'length': 1,
                'type': <String, dynamic>{'@type': 'textEntityTypeCashtag'},
              },
            ],
          },
          'link_preview': <String, dynamic>{
            'url': 'https://a.b',
            'site_name': 'A',
            'title': 'T',
            'description': <String, dynamic>{'text': 'D'},
          },
        },
      },
      senderName: 'X',
      forwardedFrom: 'Bob',
    )!;
    expect(m.edited, isTrue);
    expect(m.forwardedFrom, 'Bob');
    expect(m.entities.map((e) => e.kind), [
      EntityKind.bold,
      EntityKind.url,
    ], reason: 'empty and unknown ones are skipped');
    expect(m.preview?.title, 'T');
    expect(m.preview?.description, 'D');
    expect(m.preview?.siteName, 'A');
  });

  test('a plain message has none of them', () {
    final m = mapMessage(<String, dynamic>{
      'id': 1,
      'chat_id': 2,
      'date': 100,
      'content': <String, dynamic>{
        '@type': 'messageText',
        'text': <String, dynamic>{'text': 'hello', 'entities': <dynamic>[]},
      },
    }, senderName: 'X')!;
    expect(m.edited, isFalse);
    expect(m.forwardedFrom, isNull);
    expect(m.entities, isEmpty);
    expect(m.preview, isNull);
  });
}
