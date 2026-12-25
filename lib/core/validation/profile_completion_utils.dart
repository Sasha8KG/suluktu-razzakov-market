import '../formatters/kyrgyz_phone_formatter.dart';

/// Validation shared by the VIP request flow and its unit tests.
class ProfileCompletionUtils {
  const ProfileCompletionUtils._();

  static bool isComplete({required String name, required String phone}) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    final hasKyrgyzCountryCode = digits.startsWith('996') && digits.length == 12;
    return name.trim().length >= 2 && hasKyrgyzCountryCode &&
        KyrgyzPhoneFormatter.subscriberDigits(phone).length == 9;
  }
}
