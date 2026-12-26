/// Limits for scheduled messages. Telegram refuses times that are too close
/// or too far; checking first gives a clear message instead of a server error.
/// How often a recurring scheduled message repeats.
enum Repeat { daily, weekly }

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

  /// Most copies Cloudora schedules at once for a repeating message.
  static const maxRepeats = 10;

  /// The send times of a repeating message: [first], then every day or week,
  /// at most [count] (capped to [maxRepeats]) and never beyond [maxLead] from
  /// [now]. Telegram has no repeat feature, so each copy is a separate
  /// scheduled message.
  static List<DateTime> occurrences(
    DateTime first,
    Repeat repeat,
    int count,
    DateTime now,
  ) {
    final out = <DateTime>[];
    final n = count.clamp(1, maxRepeats);
    for (var i = 0; i < n; i++) {
      final days = repeat == Repeat.daily ? i : i * 7;
      // Calendar arithmetic (not +24h) so daylight-saving changes keep the clock time.
      final at = DateTime(
        first.year,
        first.month,
        first.day + days,
        first.hour,
        first.minute,
      );
      if (!isValid(at, now)) break;
      out.add(at);
    }
    return out;
  }
}
