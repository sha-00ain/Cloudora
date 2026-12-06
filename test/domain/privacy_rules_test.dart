import 'package:cloudora/domain/privacy/privacy_gateway.dart';
import 'package:cloudora/integrations/telegram/tdlib_privacy_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _rule(String t, [Map<String, dynamic>? extra]) => {
  '@type': 'userPrivacySettingRule$t',
  ...?extra,
};

void main() {
  group('PrivacyRules', () {
    test('audienceOf', () {
      expect(
        PrivacyRules.audienceOf([_rule('AllowAll')]),
        PrivacyAudience.everybody,
      );
      expect(
        PrivacyRules.audienceOf([
          _rule('RestrictUsers'),
          _rule('AllowContacts'),
        ]),
        PrivacyAudience.contacts,
      );
      expect(
        PrivacyRules.audienceOf([_rule('RestrictAll')]),
        PrivacyAudience.nobody,
      );
      expect(PrivacyRules.audienceOf(const []), PrivacyAudience.nobody);
    });

    test('rulesFor keeps per-user exceptions and ends with the base rule', () {
      final existing = [
        _rule('AllowUsers', {
          'user_ids': [1],
        }),
        _rule('AllowContacts'),
      ];
      final out = PrivacyRules.rulesFor(PrivacyAudience.nobody, existing);
      expect(out.map((r) => r['@type']), [
        'userPrivacySettingRuleAllowUsers',
        'userPrivacySettingRuleRestrictAll',
      ]);
      expect(out.first['user_ids'], [1]);
    });
  });

  test('TdlibPrivacyGateway reads and writes through TDLib', () async {
    final sent = <Map<String, dynamic>>[];
    final gw = TdlibPrivacyGateway(
      request: (req, {timeout = const Duration(seconds: 30)}) async {
        sent.add(req);
        if (req['@type'] == 'getUserPrivacySettingRules') {
          return {
            'rules': [_rule('AllowContacts')],
          };
        }
        return {'@type': 'ok'};
      },
    );
    expect(await gw.read(PrivacyKey.lastSeen), PrivacyAudience.contacts);
    await gw.write(PrivacyKey.lastSeen, PrivacyAudience.everybody);
    final set = sent.last;
    expect(set['@type'], 'setUserPrivacySettingRules');
    expect((set['setting'] as Map)['@type'], 'userPrivacySettingShowStatus');
    expect(((set['rules'] as Map)['rules'] as List).last, {
      '@type': 'userPrivacySettingRuleAllowAll',
    });
  });
}
