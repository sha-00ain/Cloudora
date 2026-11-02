import 'package:cloudora/app/app_edition.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the default build is the Drive edition without chat', () {
    expect(AppEdition.current, AppEdition.drive);
    expect(AppEdition.current.hasChat, isFalse);
    expect(AppEdition.drive.title, 'Cloudora Drive');
    expect(AppEdition.full.title, 'Cloudora');
    expect(AppEdition.full.hasChat, isTrue);
  });
}
