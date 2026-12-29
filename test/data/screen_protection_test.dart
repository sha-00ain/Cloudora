import 'package:cloudora/data/io/screen_protection.dart';
import 'package:cloudora/features/settings/settings_controller.dart';
import 'package:cloudora/features/settings/settings_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Store implements SettingsStore {
  Map<String, Object?> data = {};

  @override
  Future<Map<String, Object?>> load() async => data;

  @override
  Future<void> save(Map<String, Object?> values) async => data = Map.of(values);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('cloudora/window');
  final calls = <MethodCall>[];

  void answer(Object? Function(MethodCall) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (c) async {
          calls.add(c);
          return handler(c);
        });
  }

  setUp(calls.clear);
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('setSecure sends the flag and returns the native answer', () async {
    answer((_) => true);
    expect(await const ScreenProtection().setSecure(true), isTrue);
    expect(calls.single.method, 'setSecure');
    expect((calls.single.arguments as Map)['secure'], true);
  });

  test(
    'a missing native side or an error means false, never a crash',
    () async {
      // no handler registered -> MissingPluginException
      expect(await const ScreenProtection().setSecure(true), isFalse);
      answer((_) => throw PlatformException(code: 'x'));
      expect(await const ScreenProtection().setSecure(true), isFalse);
    },
  );

  test('the setting is only switched on when the device accepts it', () async {
    answer((_) => false);
    final store = _Store();
    final c = SettingsController(
      store: store,
      protection: const ScreenProtection(),
    );
    expect(await c.setBlockScreenshots(true), isFalse);
    expect(c.blockScreenshots, isFalse);
    expect(store.data['blockScreenshots'], isNull);
    answer((_) => true);
    expect(await c.setBlockScreenshots(true), isTrue);
    expect(c.blockScreenshots, isTrue);
    expect(store.data['blockScreenshots'], true);
    c.dispose();
  });

  test('a saved choice is applied again when the app starts', () async {
    answer((_) => true);
    final store = _Store()..data = {'blockScreenshots': true};
    final c = SettingsController(
      store: store,
      protection: const ScreenProtection(),
    );
    await c.load();
    expect(c.blockScreenshots, isTrue);
    expect(calls.single.method, 'setSecure');
    expect((calls.single.arguments as Map)['secure'], true);
    c.dispose();
  });

  test(
    'without a native side the controller still remembers the choice',
    () async {
      final c = SettingsController(store: _Store());
      expect(await c.setBlockScreenshots(true), isTrue);
      expect(c.blockScreenshots, isTrue);
      c.dispose();
    },
  );
}
