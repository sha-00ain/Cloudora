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

  test('a reply keyboard is mapped key by key', () {
    final kb = mapReplyKeyboard({
      '@type': 'replyMarkupShowKeyboard',
      'one_time': true,
      'input_field_placeholder': 'Pick',
      'rows': [
        [
          {
            'text': 'A',
            'type': {'@type': 'keyboardButtonTypeText'},
          },
          {
            'text': 'Call me',
            'type': {'@type': 'keyboardButtonTypeRequestPhoneNumber'},
          },
        ],
        [
          {
            'text': 'Here',
            'type': {'@type': 'keyboardButtonTypeRequestLocation'},
          },
          {
            'text': 'App',
            'type': {'@type': 'keyboardButtonTypeWebApp', 'url': 'https://app'},
          },
          {
            'text': 'Poll',
            'type': {'@type': 'keyboardButtonTypeRequestPoll'},
          },
        ],
      ],
    })!;
    expect(kb.oneTime, true);
    expect(kb.placeholder, 'Pick');
    expect(kb.rows[0][1].kind, KeyboardButtonKind.phone);
    expect(kb.rows[1][0].kind, KeyboardButtonKind.location);
    expect(kb.rows[1][1].url, 'https://app');
    expect(kb.rows[1][2].kind, KeyboardButtonKind.other);
    expect(mapReplyKeyboard({'@type': 'replyMarkupRemoveKeyboard'}), isNull);
    expect(mapReplyKeyboard(null), isNull);
  });

  test('a switch-inline button keeps its query', () {
    final rows = mapBotButtons({
      '@type': 'replyMarkupInlineKeyboard',
      'rows': [
        [
          {
            'text': 'Share',
            'type': {
              '@type': 'inlineKeyboardButtonTypeSwitchInline',
              'query': 'cats',
            },
          },
        ],
      ],
    });
    expect(rows.single.single.kind, BotButtonKind.switchInline);
    expect(rows.single.single.data, 'cats');
  });
}
