import 'package:cloudora/data/io/system_notifier.dart';
import 'package:cloudora/domain/chat/chat_gateway.dart';
import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/chat/message_notifier.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';

class _Notes implements SystemNotifier {
  final shown = <(int, String, String)>[];
  final cancelled = <int>[];

  @override
  Future<void> requestPermission() async {}
  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    bool call = false,
  }) async => shown.add((id, title, body));
  @override
  Future<void> cancel(int id) async => cancelled.add(id);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Notes notes;
  late MessageNotifier n;
  var enabled = true;
  var preview = true;
  Set<int>? only;
  final msg = message(3, chatId: 7);

  setUp(() {
    notes = _Notes();
    enabled = true;
    preview = true;
    only = null;
    n = MessageNotifier(
      gateway: FakeChatGateway(),
      notifier: notes,
      enabled: () => enabled,
      showPreview: () => preview,
      restriction: () => only,
      clock: () => msg.date,
    );
    n.onEvent(ChatChanged(summary(7, title: 'Ann')));
  });

  test('nothing while the app is in front', () {
    n.onEvent(MessageAdded(msg));
    expect(notes.shown, isEmpty);
  });

  test('a background message notifies with title and text', () {
    n.didChangeAppLifecycleState(AppLifecycleState.paused);
    n.onEvent(MessageAdded(msg));
    expect(notes.shown.single.$2, 'Ann');
    expect(notes.shown.single.$3, 'hello');
  });

  test('muted, own, switched-off, hidden-preview and restricted cases', () {
    n.didChangeAppLifecycleState(AppLifecycleState.paused);
    n.onEvent(ChatChanged(summary(7, title: 'Ann', muted: true)));
    n.onEvent(MessageAdded(msg));
    expect(notes.shown, isEmpty);

    n.onEvent(ChatChanged(summary(7, title: 'Ann')));
    n.onEvent(MessageAdded(message(4, chatId: 7, outgoing: true)));
    enabled = false;
    n.onEvent(MessageAdded(msg));
    enabled = true;
    only = {99};
    n.onEvent(MessageAdded(msg));
    expect(notes.shown, isEmpty);

    only = null;
    preview = false;
    n.onEvent(MessageAdded(msg));
    expect(notes.shown.single.$3, '');
  });

  test('coming back to the app clears what was shown', () {
    n.didChangeAppLifecycleState(AppLifecycleState.paused);
    n.onEvent(MessageAdded(msg));
    n.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(notes.cancelled, [MessageNotifier.notificationId(7)]);
  });

  test('old messages are not news', () {
    n.didChangeAppLifecycleState(AppLifecycleState.paused);
    final old = MessageNotifier(
      gateway: FakeChatGateway(),
      notifier: notes,
      enabled: () => true,
      showPreview: () => true,
      restriction: () => null,
      clock: () => msg.date.add(const Duration(hours: 1)),
    )..didChangeAppLifecycleState(AppLifecycleState.paused);
    old.onEvent(ChatChanged(summary(7)));
    old.onEvent(MessageAdded(msg));
    expect(notes.shown, isEmpty);
  });
}
