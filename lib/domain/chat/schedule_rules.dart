/// Limits for scheduled messages. Telegram refuses times that are too close
/// or too far; checking first gives a clear message instead of a server error.
abstract final class ScheduleRules {
  static const minLead = Duration(minutes: 1);
  static const maxLead = Duration(days: 365);

  static bool isValid(DateTime at, DateTime now) {
    final lead = at.difference(now);
    return lead >= minLead && lead <= maxLead;
  }

  /// A sensible first suggestion: the next full hour, at least [minLead]
  /// from [now].
  static DateTime suggest(DateTime now) {
    var t = DateTime(now.year, now.month, now.day, now.hour + 1);
    if (t.difference(now) < minLead) t = t.add(const Duration(hours: 1));
    return t;
  }
}
