import 'package:cloudora/domain/security/security_gateway.dart';
import 'package:cloudora/integrations/telegram/td_transport.dart';
import 'package:cloudora/integrations/telegram/tdlib_security_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('error mapping', () {
    expect(
      TdlibSecurityGateway.mapSecurityError('PASSWORD_HASH_INVALID'),
      SecurityError.wrongPassword,
    );
    expect(
      TdlibSecurityGateway.mapSecurityError('NEW_PASSWORD_BAD'),
      SecurityError.invalidInput,
    );
    expect(TdlibSecurityGateway.mapSecurityError('x'), SecurityError.unknown);
  });

  test('parseSession', () {
    final s = TdlibSecurityGateway.parseSession({
      'id': '123',
      'is_current': true,
      'application_name': 'Cloudora',
      'application_version': '0.9',
      'device_model': 'Pixel',
      'system_version': 'Android 15',
      'location': 'Dhaka',
      'country': 'Bangladesh',
      'last_active_date': 1700000000,
      'log_in_date': 1690000000,
    });
    expect(s.id, '123');
    expect(s.isCurrent, isTrue);
    expect(s.application, 'Cloudora 0.9');
    expect(s.device, 'Pixel, Android 15');
    expect(s.location, 'Dhaka, Bangladesh');
    expect(s.lastActive.millisecondsSinceEpoch, 1700000000 * 1000);
  });

  test('requests and parsing', () async {
    final sent = <Map<String, dynamic>>[];
    final gw = TdlibSecurityGateway(
      request: (req, {timeout = const Duration(seconds: 30)}) async {
        sent.add(req);
        switch (req['@type']) {
          case 'getActiveSessions':
            return {
              'sessions': [
                {'id': '2', 'is_current': false, 'last_active_date': 100},
                {'id': '1', 'is_current': true, 'last_active_date': 50},
              ],
            };
          case 'getBlockedMessageSenders':
            return {
              'senders': [
                {'@type': 'messageSenderUser', 'user_id': 9},
                {'@type': 'messageSenderChat', 'chat_id': 3},
              ],
            };
          case 'getUser':
            return {'first_name': 'Eve', 'last_name': 'X'};
          case 'getPasswordState':
            return {
              'has_password': true,
              'password_hint': 'pet',
              'has_recovery_email_address': false,
            };
          case 'setPassword':
            throw const TdError(400, 'PASSWORD_HASH_INVALID');
          default:
            return {'@type': 'ok'};
        }
      },
    );

    final sessions = await gw.sessions();
    expect(sessions.map((s) => s.id), ['1', '2']); // this device first

    final blocked = await gw.blockedUsers();
    expect(blocked.single.name, 'Eve X');

    await gw.unblock(9);
    expect(sent.last['@type'], 'setMessageSenderBlockList');
    expect(sent.last.containsKey('block_list'), isFalse);

    final st = await gw.passwordState();
    expect(st.hasPassword, isTrue);
    expect(st.hint, 'pet');
    expect(st.hasRecoveryEmail, isFalse);

    await gw.terminateSession('2');
    expect(sent.last['session_id'], '2');

    await expectLater(
      gw.setPassword(oldPassword: 'a', newPassword: 'b'),
      throwsA(
        isA<SecurityException>().having(
          (e) => e.kind,
          'kind',
          SecurityError.wrongPassword,
        ),
      ),
    );
  });
}
