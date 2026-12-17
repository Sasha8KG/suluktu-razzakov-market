import 'package:flutter_test/flutter_test.dart';
import 'package:suluktu_razzakov_market/core/config/app_localizations.dart';

void main() {
  test('all marketplace categories have translations in every supported language', () {
    const categories = [
      'electronics',
      'home',
      'clothing',
      'transport',
      'services',
      'food',
      'realEstate',
      'construction',
      'beauty',
      'education',
      'agriculture',
      'kids',
      'sports',
      'animals',
      'furniture',
      'other',
    ];

    for (final locale in AppLocalizations.supportedLocales) {
      final localizations = AppLocalizations(locale);
      for (final category in categories) {
        expect(
          localizations.text(category),
          isNot(category),
          reason: 'Missing $category translation for ${locale.languageCode}',
        );
      }
    }
  });
}
