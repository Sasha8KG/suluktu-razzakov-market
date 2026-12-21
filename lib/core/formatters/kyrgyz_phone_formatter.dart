import 'package:flutter/services.dart';

class KyrgyzPhoneFormatter extends TextInputFormatter {
  const KyrgyzPhoneFormatter();

  static String subscriberDigits(String value) {
    var digits = value.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('996')) digits = digits.substring(3);
    if (digits.startsWith('0')) digits = digits.substring(1);
    return digits.length > 9 ? digits.substring(0, 9) : digits;
  }

  static String internationalDigits(String value) {
    final digits = subscriberDigits(value);
    return digits.length == 9 ? '996$digits' : '';
  }

  static String format(String value) {
    final digits = subscriberDigits(value);
    if (digits.isEmpty) return '+996';
    final groups = <String>[];
    for (var i = 0; i < digits.length; i += 3) {
      groups.add(digits.substring(i, i + 3 > digits.length ? digits.length : i + 3));
    }
    return '+996 ${groups.join(' ')}';
  }

  static int _offsetAfterDigits(String formatted, int count) {
    if (count <= 0) return 4;
    var seen = 0;
    for (var i = 4; i < formatted.length; i++) {
      final code = formatted.codeUnitAt(i);
      if (code >= 48 && code <= 57 && ++seen == count) return i + 1;
    }
    return formatted.length;
  }

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final end = newValue.selection.isValid
        ? newValue.selection.extentOffset.clamp(0, newValue.text.length)
        : newValue.text.length;
    var before = newValue.text.substring(0, end).replaceAll(RegExp(r'\D'), '');
    if (before.startsWith('996')) before = before.substring(3);
    if (before.startsWith('0')) before = before.substring(1);
    final digits = subscriberDigits(newValue.text);
    final caretDigits = before.length.clamp(0, digits.length);
    final formatted = format(newValue.text);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: _offsetAfterDigits(formatted, caretDigits)),
      composing: TextRange.empty,
    );
  }
}
