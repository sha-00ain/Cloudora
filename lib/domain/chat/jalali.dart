/// Gregorian ↔ Persian (Solar Hijri) conversion, for the optional Persian
/// calendar. Pure Dart.
final class JalaliDate {
  const JalaliDate(this.year, this.month, this.day);

  final int year;
  final int month;
  final int day;

  /// Converts a Gregorian date (algorithm of Borkowski / jdf).
  factory JalaliDate.fromGregorian(int gy, int gm, int gd) {
    const gdm = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];
    final gy2 = gm > 2 ? gy + 1 : gy;
    var days =
        355666 +
        (365 * gy) +
        ((gy2 + 3) ~/ 4) -
        ((gy2 + 99) ~/ 100) +
        ((gy2 + 399) ~/ 400) +
        gd +
        gdm[gm - 1];
    var jy = -1595 + (33 * (days ~/ 12053));
    days %= 12053;
    jy += 4 * (days ~/ 1461);
    days %= 1461;
    if (days > 365) {
      jy += (days - 1) ~/ 365;
      days = (days - 1) % 365;
    }
    final jm = days < 186 ? 1 + (days ~/ 31) : 7 + ((days - 186) ~/ 30);
    final jd = 1 + (days < 186 ? days % 31 : (days - 186) % 30);
    return JalaliDate(jy, jm, jd);
  }

  @override
  String toString() =>
      '$year-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

/// Which calendar date labels use. Set from the settings.
abstract final class DateStyle {
  static bool persian = false;

  static String date(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    if (persian) {
      return JalaliDate.fromGregorian(d.year, d.month, d.day).toString();
    }
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }
}
