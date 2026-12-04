import 'package:cloudora/domain/chat/schedule_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 11, 9, 10, 30);

  test('accepts a time between one minute and one year ahead', () {
    expect(
      ScheduleRules.isValid(now.add(const Duration(minutes: 1)), now),
      isTrue,
    );
    expect(
      ScheduleRules.isValid(now.add(const Duration(days: 365)), now),
      isTrue,
    );
  });

  test('refuses past, too-close and too-far times', () {
    expect(
      ScheduleRules.isValid(now.subtract(const Duration(hours: 1)), now),
      isFalse,
    );
    expect(
      ScheduleRules.isValid(now.add(const Duration(seconds: 30)), now),
      isFalse,
    );
    expect(
      ScheduleRules.isValid(now.add(const Duration(days: 366)), now),
      isFalse,
    );
  });

  test('the suggestion is the next full hour and always valid', () {
    expect(ScheduleRules.suggest(now), DateTime(2026, 11, 9, 11));
    final late = DateTime(2026, 11, 9, 10, 59, 30);
    final s = ScheduleRules.suggest(late);
    expect(s.difference(late) >= ScheduleRules.minLead, isTrue);
    expect(ScheduleRules.isValid(s, late), isTrue);
  });
}
