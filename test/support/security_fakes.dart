import 'package:cloudora/domain/security/passcode_service.dart';
import 'package:cloudora/domain/security/security_gateway.dart';

class MemPasscodeStore implements PasscodeStore {
  PasscodeRecord? record;
  @override
  Future<PasscodeRecord?> read() async => record;
  @override
  Future<void> write(PasscodeRecord r) async => record = r;
  @override
  Future<void> clear() async => record = null;
}

class FakeSecurity implements SecurityGateway, WebsitesGateway {
  List<ConnectedWebsite> sites = [];

  @override
  Future<List<ConnectedWebsite>> connectedWebsites() async => [...sites];

  @override
  Future<void> disconnectWebsite(String id) async {
    calls.add('site-$id');
    sites = [
      for (final w in sites)
        if (w.id != id) w,
    ];
  }

  @override
  Future<void> disconnectAllWebsites() async {
    calls.add('sites-all');
    sites = [];
  }

  List<DeviceSession> devices = [
    DeviceSession(
      id: '1',
      isCurrent: true,
      application: 'Cloudora 0.9',
      device: 'Pixel, Android 15',
      location: 'Dhaka, Bangladesh',
      lastActive: DateTime(2026, 11, 8, 10),
      loggedIn: DateTime(2026, 11, 1),
    ),
    DeviceSession(
      id: '2',
      isCurrent: false,
      application: 'Telegram Desktop 5.1',
      device: 'PC, Windows 11',
      location: 'Dhaka, Bangladesh',
      lastActive: DateTime(2026, 11, 7, 9),
      loggedIn: DateTime(2026, 10, 1),
    ),
  ];
  List<BlockedUser> blocked = const [BlockedUser(id: 5, name: 'Spammer')];
  PasswordState password = const PasswordState(hasPassword: false);
  String? currentPassword;
  final calls = <String>[];
  bool failSessions = false;
  List<ProxyInfo> proxyList = [];
  var _proxyId = 0;

  @override
  Future<List<ProxyInfo>> proxies() async {
    if (failSessions) throw StateError('offline');
    return [...proxyList];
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
    calls.add('addProxy:$server:$port:${kind.name}:$enable');
    if (enable) {
      proxyList = [
        for (final p in proxyList)
          ProxyInfo(
            id: p.id,
            server: p.server,
            port: p.port,
            kind: p.kind,
            enabled: false,
          ),
      ];
    }
    proxyList = [
      ...proxyList,
      ProxyInfo(
        id: ++_proxyId,
        server: server,
        port: port,
        kind: kind,
        enabled: enable,
      ),
    ];
  }

  @override
  Future<void> enableProxy(int id) async {
    calls.add('enableProxy:$id');
    proxyList = [
      for (final p in proxyList)
        ProxyInfo(
          id: p.id,
          server: p.server,
          port: p.port,
          kind: p.kind,
          enabled: p.id == id,
        ),
    ];
  }

  @override
  Future<void> disableProxy() async {
    calls.add('disableProxy');
    proxyList = [
      for (final p in proxyList)
        ProxyInfo(
          id: p.id,
          server: p.server,
          port: p.port,
          kind: p.kind,
          enabled: false,
        ),
    ];
  }

  @override
  Future<void> removeProxy(int id) async {
    calls.add('removeProxy:$id');
    proxyList = [
      for (final p in proxyList)
        if (p.id != id) p,
    ];
  }

  @override
  Future<List<DeviceSession>> sessions() async {
    if (failSessions) throw StateError('offline');
    return [...devices];
  }

  @override
  Future<void> terminateSession(String id) async {
    calls.add('end:$id');
    devices = [
      for (final d in devices)
        if (d.id != id) d,
    ];
  }

  @override
  Future<void> terminateOtherSessions() async {
    calls.add('end-others');
    devices = [
      for (final d in devices)
        if (d.isCurrent) d,
    ];
  }

  @override
  Future<List<BlockedUser>> blockedUsers() async => [...blocked];

  @override
  Future<void> unblock(int userId) async {
    calls.add('unblock:$userId');
    blocked = [
      for (final b in blocked)
        if (b.id != userId) b,
    ];
  }

  @override
  Future<PasswordState> passwordState() async => password;

  @override
  Future<void> setPassword({
    String oldPassword = '',
    required String newPassword,
    String hint = '',
  }) async {
    if (password.hasPassword && oldPassword != currentPassword) {
      throw const SecurityException(SecurityError.wrongPassword);
    }
    calls.add('password:${newPassword.isEmpty ? 'removed' : 'set'}:$hint');
    currentPassword = newPassword.isEmpty ? null : newPassword;
    password = PasswordState(hasPassword: newPassword.isNotEmpty, hint: hint);
  }
}
