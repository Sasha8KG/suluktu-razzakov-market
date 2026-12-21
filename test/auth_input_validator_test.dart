import 'package:flutter_test/flutter_test.dart';
import 'package:suluktu_razzakov_market/core/validation/auth_input_validator.dart';

void main() {
  group('AuthInputValidator email', () {
    test('accepts a normal email and trims surrounding spaces', () {
      expect(AuthInputValidator.isValidEmail('person@example.com'), isTrue);
      expect(AuthInputValidator.isValidEmail(' person@example.kg '), isTrue);
      expect(AuthInputValidator.normalizeEmail('  PERSON@EXAMPLE.COM '), 'person@example.com');
      expect(AuthInputValidator.normalizeEmail('person@example.com'), 'person@example.com');
      expect(AuthInputValidator.isValidEmail(' USER@Example.COM '), isTrue);
    });

    test('rejects incomplete or whitespace-containing email addresses', () {
      for (final email in [
        '',
        'person',
        'person@',
        '@example.com',
        'person@example',
        'person @example.com',
        'person@example .com',
      ]) {
        expect(AuthInputValidator.isValidEmail(email), isFalse, reason: email);
      }
    });
  });

  group('AuthInputValidator email code', () {
    test('accepts exactly six digits', () {
      expect(AuthInputValidator.isValidSixDigitOtp('123456'), isTrue);
      expect(AuthInputValidator.isValidSixDigitOtp(' 123456 '), isTrue);
    });

    test('rejects short, long, or non-numeric codes', () {
      for (final code in ['12345', '1234567', '12a456', '12 456', '']) {
        expect(AuthInputValidator.isValidSixDigitOtp(code), isFalse, reason: code);
      }
    });
  });

  group('AuthInputValidator password', () {
    test('requires at least six characters', () {
      expect(AuthInputValidator.isValidPassword('12345'), isFalse);
      expect(AuthInputValidator.isValidPassword('abc123'), isTrue);
    });

    test('requires exact password confirmation', () {
      expect(AuthInputValidator.passwordsMatch('abc123', 'abc123'), isTrue);
      expect(AuthInputValidator.passwordsMatch('abc123', 'abc124'), isFalse);
    });
  });
}
