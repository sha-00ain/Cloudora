import '../../domain/privacy/privacy_gateway.dart';
import 'td_transport.dart';

/// [PrivacyGateway] over TDLib's `getUserPrivacySettingRules` and
/// `setUserPrivacySettingRules`.
class TdlibPrivacyGateway implements PrivacyGateway {
  TdlibPrivacyGateway({required TdLongRequest request}) : _request = request;

  final TdLongRequest _request;

  Future<List<dynamic>> _rules(PrivacyKey key) async {
    final r = await _request(<String, dynamic>{
      '@type': 'getUserPrivacySettingRules',
      'setting': <String, dynamic>{'@type': PrivacyRules.settingType(key)},
    });
    final rules = r['rules'];
    return rules is List ? rules : const <dynamic>[];
  }

  @override
  Future<PrivacyAudience> read(PrivacyKey key) async =>
      PrivacyRules.audienceOf(await _rules(key));

  @override
  Future<void> write(PrivacyKey key, PrivacyAudience audience) async {
    final existing = await _rules(key);
    await _request(<String, dynamic>{
      '@type': 'setUserPrivacySettingRules',
      'setting': <String, dynamic>{'@type': PrivacyRules.settingType(key)},
      'rules': <String, dynamic>{
        '@type': 'userPrivacySettingRules',
        'rules': PrivacyRules.rulesFor(audience, existing),
      },
    });
  }
}
