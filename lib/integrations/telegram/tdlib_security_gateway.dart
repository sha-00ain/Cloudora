import '../../domain/security/security_gateway.dart';
import 'td_transport.dart';

/// [SecurityGateway] over TDLib: `getActiveSessions`, `terminateSession`,
/// `terminateAllOtherSessions`, `getBlockedMessageSenders`,
/// `setMessageSenderBlockList`, `getPasswordState`, `setPassword`.
class TdlibSecurityGateway implements SecurityGateway {
  TdlibSecurityGateway({required TdLongRequest request}) : _request = request;

  final TdLongRequest _request;

  Future<Map<String, dynamic>> _send(Map<String, dynamic> req) async {
    try {
      return await _request(req);
    } on TdError catch (e) {
      throw SecurityException(mapSecurityError(e.message));
    }
  }

  static SecurityError mapSecurityError(String message) {
    final m = message.toUpperCase();
    if (m.contains('PASSWORD_HASH_INVALID') || m.contains('PASSWORD_INVALID')) {
      return SecurityError.wrongPassword;
    }
    if (m.contains('NEW_PASSWORD') ||
        m.contains('HINT') ||
        m.contains('EMAIL')) {
      return SecurityError.invalidInput;
    }
    return SecurityError.unknown;
  }

  static DateTime _date(Object? seconds) => DateTime.fromMillisecondsSinceEpoch(
    ((seconds as num?)?.toInt() ?? 0) * 1000,
  );

  /// Parses a TDLib `session` object.
  static DeviceSession parseSession(Map<String, dynamic> s) {
    String text(String k) => '${s[k] ?? ''}'.trim();
    final app = [
      text('application_name'),
      text('application_version'),
    ].where((e) => e.isNotEmpty).join(' ');
    final device = [
      text('device_model'),
      text('system_version'),
    ].where((e) => e.isNotEmpty).join(', ');
    final place = [
      text('location'),
      text('country'),
    ].where((e) => e.isNotEmpty).toSet().join(', ');
    return DeviceSession(
      id: '${s['id']}',
      isCurrent: s['is_current'] == true,
      application: app,
      device: device,
      location: place.isEmpty ? text('ip_address') : place,
      lastActive: _date(s['last_active_date']),
      loggedIn: _date(s['log_in_date']),
    );
  }

  @override
  Future<List<DeviceSession>> sessions() async {
    final r = await _send(<String, dynamic>{'@type': 'getActiveSessions'});
    final list = r['sessions'];
    final out = [
      if (list is List)
        for (final s in list)
          if (s is Map<String, dynamic>) parseSession(s),
    ];
    // This device first, then the most recently active.
    out.sort((a, b) {
      if (a.isCurrent != b.isCurrent) return a.isCurrent ? -1 : 1;
      return b.lastActive.compareTo(a.lastActive);
    });
    return out;
  }

  @override
  Future<void> terminateSession(String id) async {
    await _send(<String, dynamic>{
      '@type': 'terminateSession',
      'session_id': id,
    });
  }

  @override
  Future<void> terminateOtherSessions() async {
    await _send(<String, dynamic>{'@type': 'terminateAllOtherSessions'});
  }

  @override
  Future<List<BlockedUser>> blockedUsers() async {
    final r = await _send(<String, dynamic>{
      '@type': 'getBlockedMessageSenders',
      'block_list': <String, dynamic>{'@type': 'blockListMain'},
      'offset': 0,
      'limit': 100,
    });
    final senders = r['senders'];
    final out = <BlockedUser>[];
    if (senders is! List) return out;
    for (final s in senders) {
      if (s is! Map || s['@type'] != 'messageSenderUser') continue;
      final id = (s['user_id'] as num?)?.toInt();
      if (id == null) continue;
      var name = '$id';
      try {
        final u = await _send(<String, dynamic>{
          '@type': 'getUser',
          'user_id': id,
        });
        final n = '${u['first_name'] ?? ''} ${u['last_name'] ?? ''}'.trim();
        if (n.isNotEmpty) name = n;
      } on SecurityException {
        // keep the id as the name
      }
      out.add(BlockedUser(id: id, name: name));
    }
    return out;
  }

  @override
  Future<void> unblock(int userId) async {
    // No `block_list` means "not blocked".
    await _send(<String, dynamic>{
      '@type': 'setMessageSenderBlockList',
      'sender_id': <String, dynamic>{
        '@type': 'messageSenderUser',
        'user_id': userId,
      },
    });
  }

  @override
  Future<PasswordState> passwordState() async {
    final r = await _send(<String, dynamic>{'@type': 'getPasswordState'});
    return PasswordState(
      hasPassword: r['has_password'] == true,
      hint: '${r['password_hint'] ?? ''}',
      hasRecoveryEmail: r['has_recovery_email_address'] == true,
    );
  }

  @override
  Future<void> setPassword({
    String oldPassword = '',
    required String newPassword,
    String hint = '',
  }) async {
    await _send(<String, dynamic>{
      '@type': 'setPassword',
      'old_password': oldPassword,
      'new_password': newPassword,
      'new_hint': hint,
      'set_recovery_email_address': false,
      'new_recovery_email_address': '',
    });
  }
}
