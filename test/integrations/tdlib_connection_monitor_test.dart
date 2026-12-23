import 'dart:async';

import 'package:cloudora/domain/connectivity/connection_monitor.dart';
import 'package:cloudora/integrations/telegram/tdlib_connection_monitor.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _update(String state) => <String, dynamic>{
  '@type': 'updateConnectionState',
  'state': <String, dynamic>{'@type': state},
};

void main() {
  test('maps every TDLib connection state', () {
    expect(
      connectionStatusOf(_update('connectionStateReady')),
      ConnectionStatus.online,
    );
    expect(
      connectionStatusOf(_update('connectionStateWaitingForNetwork')),
      ConnectionStatus.offline,
    );
    for (final s in [
      'connectionStateConnecting',
      'connectionStateConnectingToProxy',
      'connectionStateUpdating',
    ]) {
      expect(
        connectionStatusOf(_update(s)),
        ConnectionStatus.connecting,
        reason: s,
      );
    }
    expect(connectionStatusOf(_update('connectionStateNew')), isNull);
    expect(
      connectionStatusOf(<String, dynamic>{'@type': 'updateOption'}),
      isNull,
    );
    expect(
      connectionStatusOf(<String, dynamic>{'@type': 'updateConnectionState'}),
      isNull,
    );
  });

  test(
    'monitor starts unknown, reports changes once, ignores other updates',
    () async {
      final updates = StreamController<Map<String, dynamic>>.broadcast();
      final monitor = TdlibConnectionMonitor(updates.stream);
      final seen = <ConnectionStatus>[];
      monitor.changes.listen(seen.add);
      expect(monitor.current, ConnectionStatus.unknown);

      updates
        ..add(<String, dynamic>{'@type': 'updateOption'})
        ..add(_update('connectionStateWaitingForNetwork'))
        ..add(_update('connectionStateWaitingForNetwork'))
        ..add(_update('connectionStateReady'));
      await Future<void>.delayed(Duration.zero);

      expect(seen, [ConnectionStatus.offline, ConnectionStatus.online]);
      expect(monitor.current, ConnectionStatus.online);
      await monitor.dispose();
      await updates.close();
    },
  );
}
