import 'package:cloudora/domain/auth/phone_validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('validatePhone', () {
    test('builds E.164 from country code and national number', () {
      final r = validatePhone(countryCode: '880', nationalNumber: '1712345678');
      expect(r, isA<PhoneValid>());
      expect((r as PhoneValid).e164, '+8801712345678');
    });

    test('accepts a leading + and spaces/dashes in the inputs', () {
      final r = validatePhone(
        countryCode: ' +44 ',
        nationalNumber: '7911 123-456',
      );
      expect((r as PhoneValid).e164, '+447911123456');
    });

    test('drops a single national trunk zero', () {
      final r = validatePhone(
        countryCode: '880',
        nationalNumber: '01712345678',
      );
      expect((r as PhoneValid).e164, '+8801712345678');
    });

    test('rejects empty and malformed country codes', () {
      expect(
        (validatePhone(countryCode: '', nationalNumber: '1712345678')
                as PhoneInvalid)
            .problem,
        PhoneProblem.emptyCountryCode,
      );
      for (final bad in ['0', '0880', '12345', 'ab']) {
        expect(
          (validatePhone(countryCode: bad, nationalNumber: '1712345678')
                  as PhoneInvalid)
              .problem,
          PhoneProblem.badCountryCode,
          reason: bad,
        );
      }
    });

    test('rejects empty, short, non-numeric and over-long numbers', () {
      PhoneProblem problemFor(String n) =>
          (validatePhone(countryCode: '1', nationalNumber: n) as PhoneInvalid)
              .problem;
      expect(problemFor(''), PhoneProblem.emptyNumber);
      expect(problemFor('12'), PhoneProblem.badNumber);
      expect(problemFor('12a456'), PhoneProblem.badNumber);
      expect(problemFor('1' * 15), PhoneProblem.badNumber); // total > 15 digits
    });

    test('accepts the maximum E.164 length of 15 digits', () {
      final r = validatePhone(countryCode: '1', nationalNumber: '2' * 14);
      expect(r, isA<PhoneValid>());
    });
  });

  group('isPlausibleLoginCode', () {
    test('accepts 4-8 digits only', () {
      expect(isPlausibleLoginCode('12345'), isTrue);
      expect(isPlausibleLoginCode(' 12345 '), isTrue);
      expect(isPlausibleLoginCode('123'), isFalse);
      expect(isPlausibleLoginCode('123456789'), isFalse);
      expect(isPlausibleLoginCode('12a45'), isFalse);
      expect(isPlausibleLoginCode(''), isFalse);
    });
  });
}
