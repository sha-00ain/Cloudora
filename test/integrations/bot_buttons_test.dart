import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/integrations/telegram/tdlib_chat_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('inline keyboard rows and kinds are mapped', () {
    final rows = mapBotButtons({
      '@type': 'replyMarkupInlineKeyboard',
      'rows': [
        [
          {
            'text': 'Yes',
            'type': {
              '@type': 'inlineKeyboardButtonTypeCallback',
              'data': 'eQ==',
            },
          },
          {
            'text': 'Site',
            'type': {
              '@type': 'inlineKeyboardButtonTypeUrl',
              'url': 'https://a.b',
            },
          },
        ],
        [
          {
            'text': 'App',
            'type': {
              '@type': 'inlineKeyboardButtonTypeWebApp',
              'url': 'https://app',
            },
          },
          {
            'text': 'Pay',
            'type': {'@type': 'inlineKeyboardButtonTypeBuy'},
          },
        ],
      ],
    });
    expect(rows.length, 2);
    expect(rows[0][0].kind, BotButtonKind.callback);
    expect(rows[0][0].data, 'eQ==');
    expect(rows[0][1].kind, BotButtonKind.url);
    expect(rows[1][0].kind, BotButtonKind.webApp);
    expect(rows[1][1].kind, BotButtonKind.other);
  });

  test('reply keyboards and nothing give no buttons', () {
    expect(mapBotButtons(null), isEmpty);
    expect(
      mapBotButtons({'@type': 'replyMarkupShowKeyboard', 'rows': []}),
      isEmpty,
    );
  });
}
