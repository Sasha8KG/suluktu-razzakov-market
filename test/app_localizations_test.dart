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
      'service_tamada',
      'service_event_halls',
      'service_photo_zone',
      'service_plumbing',
      'service_construction',
      'service_installation',
      'service_dismantling',
      'service_electrical',
      'service_cleaning',
      'service_catering',
      'service_transport',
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

  test('service subcategories have readable translations in all supported languages', () {
    const keys = [
      'service_tamada',
      'service_event_halls',
      'service_photo_zone',
      'service_plumbing',
      'service_construction',
      'service_installation',
      'service_dismantling',
      'service_electrical',
      'service_cleaning',
      'service_catering',
      'service_transport',
    ];
    for (final locale in AppLocalizations.supportedLocales) {
      final localizations = AppLocalizations(locale);
      for (final key in keys) {
        final value = localizations.text(key);
        expect(value, isNot(key), reason: 'Missing service translation');
        expect(value.trim(), isNotEmpty, reason: 'Empty service translation');
      }
    }
  });

  test('VIP price explains unlimited listings in every language', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final price = AppLocalizations(locale).text('vipPrice');
      expect(price, isNot(contains('5')), reason: 'Old VIP quota remains for ${locale.languageCode}');
      expect(price, contains('{price}'), reason: 'Price placeholder missing for ${locale.languageCode}');
    }
  });

  test('chat refresh and response-rating guidance are translated in every language', () {
    const keys = ['sellerReplyRequired', 'refreshMessages', 'chatRefreshFailed'];
    for (final locale in AppLocalizations.supportedLocales) {
      final localizations = AppLocalizations(locale);
      for (final key in keys) {
        expect(localizations.text(key), isNot(key),
            reason: 'Missing $key translation for ${locale.languageCode}');
      }
    }
  });

  test('VIP payment and dispatcher labels are translated in every language', () {
    const keys = [
      'vipSubscription', 'vipPrice', 'vipPriceLabel', 'mbankNumber', 'paymentQr', 'signInRequired',
      'receiptTooLarge', 'receiptInvalidType',
      'paymentReference', 'sendVipRequest', 'dispatcherCabinet',
      'paymentSettings', 'saveSettings', 'selectQr', 'removeQr',
      'vipRequests', 'approve', 'reject', 'statusPending', 'statusApproved', 'statusRejected',
    ];
    for (final locale in AppLocalizations.supportedLocales) {
      final localizations = AppLocalizations(locale);
      for (final key in keys) {
        expect(localizations.text(key), isNot(key),
            reason: 'Missing $key translation for ${locale.languageCode}');
      }
    }
  });

  test('home controls and listing sorting are translated in all supported languages', () {
    const keys = ["myProfile","signOut","refreshListings","clearSearch","addFavorite","removeFavorite","sortListings","sortNewest","sortPriceLow","sortPriceHigh","resultsFound","resetSearchFilters"];
    for (final locale in AppLocalizations.supportedLocales) {
      final localizations = AppLocalizations(locale);
      for (final key in keys) {
        expect(localizations.text(key), isNot(key),
            reason: 'Missing $key translation for ${locale.languageCode}');
      }
    }
  });

  test('listing photo recovery messages are translated in all supported languages', () {
    const keys = ['photoUploadFailed', 'listingSaveFailed'];
    for (final locale in AppLocalizations.supportedLocales) {
      final localizations = AppLocalizations(locale);
      for (final key in keys) {
        expect(localizations.text(key), isNot(key),
            reason: 'Missing $key translation for ${locale.languageCode}');
      }
    }
  });

}
