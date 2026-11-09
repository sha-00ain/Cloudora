import 'package:cloudora/app/account_host.dart';
import 'package:cloudora/domain/accounts/accounts_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemStore implements AccountStore {
  String? data;
  @override
  Future<String?> read() async => data;
  @override
  Future<void> write(String json) async => data = json;
}

void main() {
  testWidgets('closes the old client before opening the next', (tester) async {
    final log = <String>[];
    final c = AccountsController(
      store: _MemStore(),
      wipe: (_) async {},
      clockMillis: () => 5,
    );
    await c.load();
    await tester.pumpWidget(
      AccountHost(
        controller: c,
        factory: (a) async {
          log.add('open ${a.id}');
          return (
            app: Directionality(
              textDirection: TextDirection.ltr,
              child: Text('app ${a.id}'),
            ),
            close: () async => log.add('close ${a.id}'),
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('app main'), findsOneWidget);

    await c.addAccount();
    await tester.pumpAndSettle();
    expect(find.text('app a5'), findsOneWidget);
    expect(log, ['open main', 'close main', 'open a5']);
  });
}
