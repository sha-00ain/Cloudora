import '../../domain/security/security_gateway.dart';
import 'td_transport.dart';

/// [SecurityGateway] over TDLib: `getActiveSessions`, `terminateSession`,
/// `terminateAllOtherSessions`, `getBlockedMessageSenders`,
/// `setMessageSenderBlockList`, `getPasswordState`, `setPassword`.
class TdlibSecurityGateway
    implements SecurityGateway, AccountToolsGateway, WebsitesGateway {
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
  Future<List<ConnectedWebsite>> connectedWebsites() async {
    final r = await _send(<String, dynamic>{'@type': 'getConnectedWebsites'});
    final list = r['websites'];
    final bots = <int, String>{};
    final out = <ConnectedWebsite>[];
    if (list is! List) return out;
    for (final w in list) {
      if (w is! Map) continue;
      final botId = (w['bot_user_id'] as num?)?.toInt() ?? 0;
      if (botId != 0 && !bots.containsKey(botId)) {
        try {
          final u = await _send(<String, dynamic>{
            '@type': 'getUser',
            'user_id': botId,
          });
          bots[botId] = '${u['first_name'] ?? ''}'.trim();
        } on Object {
          bots[botId] = '';
        }
      }
      out.add(
        ConnectedWebsite(
          id: '${w['id']}',
          domain: '${w['domain_name'] ?? ''}',
          botName: bots[botId] ?? '',
          browser: '${w['browser'] ?? ''}',
          location: '${w['location'] ?? ''}',
          lastActive: _date(w['last_active_date']),
        ),
      );
    }
    out.sort((a, b) => b.lastActive.compareTo(a.lastActive));
    return out;
  }

  @override
  Future<void> disconnectWebsite(String id) async {
    await _send(<String, dynamic>{
      '@type': 'disconnectWebsite',
      'website_id': int.tryParse(id) ?? 0,
    });
  }

  @override
  Future<void> disconnectAllWebsites() async {
    await _send(<String, dynamic>{'@type': 'disconnectAllWebsites'});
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

  static ProxyKind _kind(Object? type) {
    final t = type is Map ? type['@type'] : null;
    return switch (t) {
      'proxyTypeHttp' => ProxyKind.http,
      'proxyTypeMtproto' => ProxyKind.mtproto,
      _ => ProxyKind.socks5,
    };
  }

  /// Parses a TDLib `proxy` object.
  static ProxyInfo parseProxy(Map<String, dynamic> p) => ProxyInfo(
    id: (p['id'] as num?)?.toInt() ?? 0,
    server: '${p['server'] ?? ''}',
    port: (p['port'] as num?)?.toInt() ?? 0,
    kind: _kind(p['type']),
    enabled: p['is_enabled'] == true,
  );

  @override
  Future<List<ProxyInfo>> proxies() async {
    final r = await _send(<String, dynamic>{'@type': 'getProxies'});
    final list = r['proxies'];
    return [
      if (list is List)
        for (final p in list)
          if (p is Map<String, dynamic>) parseProxy(p),
    ];
  }

  @override
  Future<void> addProxy({
    required String server,
    required int port,
    required ProxyKind kind,
    String username = '',
    String password = '',
    String secret = '',
    bool enable = true,
  }) async {
    final type = switch (kind) {
      ProxyKind.socks5 => <String, dynamic>{
        '@type': 'proxyTypeSocks5',
        'username': username,
        'password': password,
      },
      ProxyKind.http => <String, dynamic>{
        '@type': 'proxyTypeHttp',
        'username': username,
        'password': password,
        'http_only': false,
      },
      ProxyKind.mtproto => <String, dynamic>{
        '@type': 'proxyTypeMtproto',
        'secret': secret,
      },
    };
    await _send(<String, dynamic>{
      '@type': 'addProxy',
      'server': server.trim(),
      'port': port,
      'enable': enable,
      'type': type,
    });
  }

  @override
  Future<void> enableProxy(int id) =>
      _send(<String, dynamic>{'@type': 'enableProxy', 'proxy_id': id});

  @override
  Future<void> disableProxy() =>
      _send(<String, dynamic>{'@type': 'disableProxy'});

  @override
  Future<void> removeProxy(int id) =>
      _send(<String, dynamic>{'@type': 'removeProxy', 'proxy_id': id});

  @override
  Future<int> accountTtlDays() async {
    final r = await _send(<String, dynamic>{'@type': 'getAccountTtl'});
    final days = r['days'];
    return days is int ? days : 180;
  }

  @override
  Future<void> setAccountTtlDays(int days) async {
    await _send(<String, dynamic>{
      '@type': 'setAccountTtl',
      'ttl': <String, dynamic>{'@type': 'accountTtl', 'days': days},
    });
  }

  @override
  Future<void> clearPaymentInfo() async {
    await _send(<String, dynamic>{'@type': 'deleteSavedOrderInfo'});
    await _send(<String, dynamic>{'@type': 'deleteSavedCredentials'});
  }

  @override
  Future<void> deleteSyncedContacts() async {
    await _send(<String, dynamic>{'@type': 'clearImportedContacts'});
  }

  @override
  Future<void> setDefaultAutoDelete(int seconds) async {
    await _send(<String, dynamic>{
      '@type': 'setDefaultMessageAutoDeleteTime',
      'message_auto_delete_time': <String, dynamic>{
        '@type': 'messageAutoDeleteTime',
        'time': seconds,
      },
    });
  }

  @override
  Future<void> setSuggestFrequent(bool on) async {
    await _send(<String, dynamic>{
      '@type': 'setOption',
      'name': 'disable_top_chats',
      'value': <String, dynamic>{'@type': 'optionValueBoolean', 'value': !on},
    });
  }

  @override
  Future<void> resetNotifications() async {
    await _send(<String, dynamic>{'@type': 'resetAllNotificationSettings'});
  }
}
