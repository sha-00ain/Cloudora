/// Result of validating a phone number entered as country code + national part.
sealed class PhoneValidation {
  const PhoneValidation();
}

final class PhoneValid extends PhoneValidation {
  const PhoneValid(this.e164);

  /// Normalised E.164 string, e.g. `+8801712345678`.
  final String e164;
}

enum PhoneProblem { emptyCountryCode, badCountryCode, emptyNumber, badNumber }

final class PhoneInvalid extends PhoneValidation {
  const PhoneInvalid(this.problem);
  final PhoneProblem problem;
}

/// Validates locally before contacting Telegram. This is a format check only;
/// Telegram remains the authority on whether the number can receive a code.
PhoneValidation validatePhone({
  required String countryCode,
  required String nationalNumber,
}) {
  final cc = countryCode.replaceAll(RegExp(r'[\s+\-()]'), '');
  final nn = nationalNumber.replaceAll(RegExp(r'[\s\-().]'), '');

  if (cc.isEmpty) return const PhoneInvalid(PhoneProblem.emptyCountryCode);
  if (!RegExp(r'^[1-9][0-9]{0,2}$').hasMatch(cc)) {
    return const PhoneInvalid(PhoneProblem.badCountryCode);
  }
  if (nn.isEmpty) return const PhoneInvalid(PhoneProblem.emptyNumber);
  if (!RegExp(r'^[0-9]+$').hasMatch(nn)) {
    return const PhoneInvalid(PhoneProblem.badNumber);
  }

  // Strip a single leading trunk zero (common national format, e.g. 017...).
  final digits = nn.startsWith('0') ? nn.substring(1) : nn;
  final total = cc.length + digits.length;
  if (digits.length < 4 || total > 15) {
    return const PhoneInvalid(PhoneProblem.badNumber);
  }
  return PhoneValid('+$cc$digits');
}

/// Validates a login code: digits only, 4-8 long.
bool isPlausibleLoginCode(String code) =>
    RegExp(r'^[0-9]{4,8}$').hasMatch(code.trim());
