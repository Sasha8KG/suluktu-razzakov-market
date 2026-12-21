import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suluktu_razzakov_market/core/formatters/kyrgyz_phone_formatter.dart';

void main() {
  const formatter = KyrgyzPhoneFormatter();

  TextEditingValue apply(String value, {int? cursor}) {
    return formatter.formatEditUpdate(
      const TextEditingValue(text: '+996'),
      TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: cursor ?? value.length),
      ),
    );
  }

  test('removes leading zero and formats nine digits', () {
    expect(apply('0777463735').text, '+996 777 463 735');
  });

  test('removes pasted country code', () {
    expect(apply('996777463735').text, '+996 777 463 735');
  });

  test('keeps already formatted Kyrgyz number', () {
    expect(apply('+996 777 463 735').text, '+996 777 463 735');
  });

  test('limits subscriber number to nine digits', () {
    expect(apply('77746373599').text, '+996 777 463 735');
  });

  test('keeps cursor next to the same subscriber digit', () {
    final value = apply('0777463735', cursor: 4);
    expect(value.text, '+996 777 463 735');
    expect(value.selection.extentOffset, 8);
  });
}
