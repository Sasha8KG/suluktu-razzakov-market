import '../formatters/kyrgyz_phone_formatter.dart';

/// Validation shared by the VIP request flow and its unit tests.
class ProfileCompletionUtils {
  const ProfileCompletionUtils._();

  static bool isComplete({required String name, required String phone}) {
    return name.trim().length >= 2 &&
        KyrgyzPhoneFormatter.subscriberDigits(phone).length == 9;
  }
}
