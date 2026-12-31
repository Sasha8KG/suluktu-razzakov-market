class ListingSearchUtils {
  const ListingSearchUtils._();

  static String normalizeText(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// Matches every query word, regardless of the order in which words appear.
  static bool matchesQuery(String query, Iterable<String> fields) {
    final normalizedQuery = normalizeText(query);
    if (normalizedQuery.isEmpty) return true;
    final searchableText = normalizeText(fields.join(' '));
    final words = normalizedQuery.split(' ').where((word) => word.isNotEmpty);
    return words.every(searchableText.contains);
  }

  /// Scores a matching listing so title matches appear before description-only matches.
  /// The score is deterministic and does not depend on currency or listing age.
  static int relevanceScore(
    String query, {
    required String title,
    required String description,
    required String category,
    String phone = '',
  }) {
    final normalizedQuery = normalizeText(query);
    if (normalizedQuery.isEmpty) return 0;

    final normalizedTitle = normalizeText(title);
    final normalizedDescription = normalizeText(description);
    final normalizedCategory = normalizeText(category);
    final normalizedPhoneQuery = normalizePhone(query);
    final normalizedListingPhone = normalizePhone(phone);
    var score = 0;

    if (normalizedPhoneQuery.length >= 3 && normalizedListingPhone.isNotEmpty) {
      if (normalizedListingPhone == normalizedPhoneQuery) {
        score += 900;
      } else if (normalizedListingPhone.contains(normalizedPhoneQuery)) {
        score += 450;
      }
    }

    if (normalizedTitle == normalizedQuery) {
      score += 1000;
    } else if (normalizedTitle.startsWith(normalizedQuery)) {
      score += 700;
    } else if (normalizedTitle.contains(normalizedQuery)) {
      score += 500;
    }

    for (final word in normalizedQuery.split(' ').where((item) => item.isNotEmpty)) {
      if (normalizedTitle.contains(word)) {
        score += 120;
      } else if (normalizedCategory.contains(word)) {
        score += 60;
      } else if (normalizedDescription.contains(word)) {
        score += 20;
      }
    }
    return score;
  }

  /// Keeps digits only and removes the Kyrgyz country code or local trunk zero.
  static String normalizePhone(String value) {
    var digits = value.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('996')) digits = digits.substring(3);
    if (digits.startsWith('0')) digits = digits.substring(1);
    return digits;
  }

  /// Parses common price formats without treating thousands separators as decimals.
  static double? parsePrice(String raw) {
    if (raw.trim().startsWith('-')) return null;
    var value = raw.replaceAll(RegExp(r'[^0-9,.]'), '');
    if (value.isEmpty) return null;
    final comma = value.lastIndexOf(',');
    final dot = value.lastIndexOf('.');
    final separator = comma > dot ? comma : dot;
    if (separator >= 0) {
      final decimals = value.length - separator - 1;
      if (decimals == 1 || decimals == 2) {
        final whole = value.substring(0, separator).replaceAll(RegExp(r'[,.]'), '');
        final fraction = value.substring(separator + 1).replaceAll(RegExp(r'[,.]'), '');
        value = '$whole.$fraction';
      } else {
        value = value.replaceAll(RegExp(r'[,.]'), '');
      }
    }
    final parsed = double.tryParse(value);
    return parsed != null && parsed.isFinite && parsed >= 0 ? parsed : null;
  }

  /// Formats a price for display without changing the stored/input value.
  /// Uses a space for thousands and a comma for fractional digits.
  static String formatPrice(String raw) {
    final parsed = parsePrice(raw);
    if (parsed == null) return raw.trim();

    final fixed = parsed.toStringAsFixed(2);
    final parts = fixed.split('.');
    final whole = parts.first;
    final grouped = StringBuffer();
    for (var index = 0; index < whole.length; index++) {
      if (index > 0 && (whole.length - index) % 3 == 0) {
        grouped.write(' ');
      }
      grouped.write(whole[index]);
    }
    var fraction = parts.length > 1 ? parts[1] : '';
    while (fraction.endsWith('0')) {
      fraction = fraction.substring(0, fraction.length - 1);
    }
    return fraction.isEmpty ? grouped.toString() : '${grouped.toString()},$fraction';
  }

  /// Stable display grouping; currency groups are not exchange-rate converted.
  static int currencyGroup(String currency) {
    switch (currency.trim().toUpperCase()) {
      case 'KGS':
        return 0;
      case 'USD':
        return 1;
      default:
        return 2;
    }
  }
}
