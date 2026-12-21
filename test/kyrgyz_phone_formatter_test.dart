import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suluktu_razzakov_market/core/formatters/kyrgyz_phone_formatter.dart';

void main() {
  group('KyrgyzPhoneFormatter', () {
    const formatter = KyrgyzPhoneFormatter();

    test('keeps the fixed +996 prefix when the field is empty', () {
      expect(KyrgyzPhoneFormatter.format(''), '+996');
      expect(KyrgyzPhoneFormatter.format('+996'), '+996');
    });

    test('removes a leading zero from a local number', () {
      expect(
        KyrgyzPhoneFormatter.format('0777 463 735'),
        '+996 777 463 735',
      );
    });

    test('normalizes a pasted number with the country code', () {
      expect(
        KyrgyzPhoneFormatter.format('996777463735'),
        '+996 777 463 735',
      );
    });

    test('normalizes a local number with punctuation and a leading zero', () {
      expect(
        KyrgyzPhoneFormatter.format('+996 0 (777) 463-735'),
        '+996 777 463 735',
      );
    });

    test('normalizes punctuation and spaces in pasted numbers', () {
      expect(
        KyrgyzPhoneFormatter.format('+996 (777) 463-735'),
        '+996 777 463 735',
      );
    });

    test('creates an international dialing number from a formatted Kyrgyz number', () {
      expect(KyrgyzPhoneFormatter.internationalDigits('+996 777 463 735'), '996777463735');
    });

    test('creates an international dialing number from a local number with zero', () {
      expect(KyrgyzPhoneFormatter.internationalDigits('0777 463 735'), '996777463735');
    });

    test('does not duplicate the country code', () {
      expect(KyrgyzPhoneFormatter.internationalDigits('996777463735'), '996777463735');
    });

    test('rejects incomplete international dialing numbers', () {
      expect(KyrgyzPhoneFormatter.internationalDigits('+996 777 463 73'), isEmpty);
      expect(KyrgyzPhoneFormatter.internationalDigits(''), isEmpty);
    });

    test('keeps a partially entered number editable without changing the prefix', () {
      expect(KyrgyzPhoneFormatter.format('0777'), '+996 777');
      expect(KyrgyzPhoneFormatter.format('996 777'), '+996 777');
    });

    test('limits the subscriber number to nine digits', () {
      expect(
        KyrgyzPhoneFormatter.format('777463735999'),
        '+996 777 463 735',
      );
      expect(
        KyrgyzPhoneFormatter.subscriberDigits('777463735999'),
        '777463735',
      );
    });

    test('keeps the cursor after the same subscriber digit', () {
      final result = formatter.formatEditUpdate(
        const TextEditingValue(text: '+996 777 463 735'),
        const TextEditingValue(
          text: '0777 463 735',
          selection: TextSelection.collapsed(offset: 5),
        ),
      );

      expect(result.text, '+996 777 463 735');
      expect(result.selection.extentOffset, 8);
    });
  });
}
