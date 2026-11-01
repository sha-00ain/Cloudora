import 'package:cloudora/core/format_bytes.dart';
import 'package:cloudora/data/io/io_local_file_system.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formatBytes', () {
    expect(formatBytes(0), '0 B');
    expect(formatBytes(1023), '1023 B');
    expect(formatBytes(1024), '1 KB');
    expect(formatBytes(1536), '1.5 KB');
    expect(formatBytes(5 * 1024 * 1024), '5 MB');
    expect(formatBytes(150 * 1024 * 1024), '150 MB');
    expect(formatBytes(3 * 1024 * 1024 * 1024), '3 GB');
    expect(formatBytes(-1), '-');
  });

  group('safeDiskName', () {
    test('keeps ordinary names', () {
      expect(safeDiskName('report 2026.pdf'), 'report 2026.pdf');
      expect(safeDiskName('ছবি.jpg'), 'ছবি.jpg');
    });

    test('replaces characters Windows forbids', () {
      expect(safeDiskName('a<b>c:d"e|f?g*h'), 'a_b_c_d_e_f_g_h');
      expect(safeDiskName('x\ty'), 'x_y');
    });

    test('trailing dots/spaces and empty names', () {
      expect(safeDiskName('name. .'), 'name');
      expect(safeDiskName('...'), 'file');
    });

    test('reserved device names are prefixed', () {
      expect(safeDiskName('CON'), '_CON');
      expect(safeDiskName('nul.txt'), '_nul.txt');
      expect(safeDiskName('com1'), '_com1');
      expect(safeDiskName('console.txt'), 'console.txt');
    });

    test('is never longer than the name limit', () {
      expect(safeDiskName('a' * 400).length, lessThanOrEqualTo(255));
    });
  });
}
