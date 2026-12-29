import 'package:cloudora/app/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('obfuscated hash decodes back', () {
    const plain = 'abc123';
    const key = [0x11, 0x22, 0x33, 0x44, 0x55, 0x66];
    String hex(List<int> b) =>
        b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();
    final enc = [
      for (var i = 0; i < plain.length; i++) plain.codeUnitAt(i) ^ key[i],
    ];
    expect(AppConfig.decodeHash(hex(enc), hex(key)), plain);
  });

  test('bad input gives an empty hash', () {
    expect(AppConfig.decodeHash('', ''), '');
    expect(AppConfig.decodeHash('zz', 'zz'), '');
    expect(AppConfig.decodeHash('aa', 'aabb'), '');
  });
}
