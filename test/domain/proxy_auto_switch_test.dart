import 'dart:async';

import 'package:cloudora/domain/connectivity/connection_monitor.dart';
import 'package:cloudora/domain/security/proxy_auto_switch.dart';
import 'package:cloudora/domain/security/security_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

class _Monitor implements ConnectionMonitor {
  // ignore: close_sinks
  final controller = StreamController<ConnectionStatus>.broadcast();
  @override
  ConnectionStatus current = ConnectionStatus.online;
  @override
  Stream<ConnectionStatus> get changes => controller.stream;
}

class _Gateway implements SecurityGateway {
  List<ProxyInfo> list = const [];
  final enabledIds = <int>[];

  @override
  Future<List<ProxyInfo>> proxies() async => list;

  @override
  Future<void> enableProxy(int id) async => enabledIds.add(id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ProxyInfo _p(int id, {bool on = false}) => ProxyInfo(
  id: id,
  server: 's$id',
  port: 443,
  kind: ProxyKind.socks5,
  enabled: on,
);

void main() {
  test('switches to the next proxy when connecting takes too long', () async {
    final m = _Monitor();
    final g = _Gateway()..list = [_p(1, on: true), _p(2), _p(3)];
    final s = ProxyAutoSwitcher(
      monitor: m,
      gateway: g,
      enabled: () => true,
      wait: const Duration(milliseconds: 20),
    )..start();
    m.controller.add(ConnectionStatus.connecting);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(g.enabledIds, [2]);
    s.dispose();
    await m.controller.close();
  });

  test('does nothing when connected again in time or switched off', () async {
    final m = _Monitor();
    final g = _Gateway()..list = [_p(1, on: true), _p(2)];
    var active = true;
    final s = ProxyAutoSwitcher(
      monitor: m,
      gateway: g,
      enabled: () => active,
      wait: const Duration(milliseconds: 40),
    )..start();
    m.controller.add(ConnectionStatus.connecting);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    m.controller.add(ConnectionStatus.online);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(g.enabledIds, isEmpty);
    active = false;
    m.controller.add(ConnectionStatus.connecting);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(g.enabledIds, isEmpty);
    s.dispose();
    await m.controller.close();
  });
}
