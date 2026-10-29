import 'package:flutter/foundation.dart';

/// Minimal logger that never prints request payloads. Only event names and
/// structured error categories are accepted, so secrets cannot leak by
/// accident (codes, passwords, keys and phone numbers are never passed in).
class AppLog {
  const AppLog._();

  static void event(String name, [Map<String, String> safeFields = const {}]) {
    if (!kDebugMode) return;
    final fields = safeFields.entries
        .map((e) => '${e.key}=${redact(e.value)}')
        .join(' ');
    debugPrint('[cloudora] $name${fields.isEmpty ? '' : ' $fields'}');
  }

  /// Defensive redaction for values that should already be non-sensitive.
  static String redact(String value) {
    var v = value.replaceAll(RegExp(r'\+?[0-9]{7,}'), '[number]');
    if (v.length > 80) v = '${v.substring(0, 80)}...';
    return v;
  }
}
