class AuthInputValidator {
  const AuthInputValidator._();

  static String normalizeEmail(String value) => value.trim().toLowerCase();

  static bool isValidEmail(String value) {
    final email = normalizeEmail(value);
    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}

  static bool isValidSixDigitOtp(String value) =>
      RegExp(r'^\d{6}$').hasMatch(value.trim());

  static bool isValidPassword(String value) => value.length >= 6;

  static bool passwordsMatch(String password, String confirmation) =>
      password == confirmation;
}
).hasMatch(email);
  }

  static bool isValidSixDigitOtp(String value) =>
      RegExp(r'^\d{6}$').hasMatch(value.trim());

  static bool isValidPassword(String value) => value.length >= 6;

  static bool passwordsMatch(String password, String confirmation) =>
      password == confirmation;
}
