import 'package:flutter_test/flutter_test.dart';
import 'package:suluktu_razzakov_market/core/validation/profile_completion_utils.dart';

void main() {
  group('ProfileCompletionUtils.isComplete', () {
    test('accepts a name and complete Kyrgyz phone number', () {
      expect(
        ProfileCompletionUtils.isComplete(
          name: 'Айбек Токтосунов',
          phone: '+996 555 123 456',
        ),
        isTrue,
      );
    });

    test('trims whitespace around the name', () {
      expect(
        ProfileCompletionUtils.isComplete(
          name: '  Айбек  ',
          phone: '+996555123456',
        ),
        isTrue,
      );
    });

    test('rejects an empty or one-character name', () {
      for (final name in ['', ' ', 'А']) {
        expect(
          ProfileCompletionUtils.isComplete(
            name: name,
            phone: '+996555123456',
          ),
          isFalse,
        );
      }
    });

    test('rejects incomplete or non-Kyrgyz phone numbers', () {
      for (final phone in ['', '+996', '+996 555 123', '+7 555 123 456', '555 123 456', '+996 0555 123 456']) {
        expect(
          ProfileCompletionUtils.isComplete(
            name: 'Айбек',
            phone: phone,
          ),
          isFalse,
        );
      }
    });
  });
}
