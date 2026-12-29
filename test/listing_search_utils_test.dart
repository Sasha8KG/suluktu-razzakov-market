import 'package:flutter_test/flutter_test.dart';
import 'package:suluktu_razzakov_market/core/utils/listing_search_utils.dart';

void main() {
  group('ListingSearchUtils', () {
    test('normalizes search text once without changing its contents', () {
      expect(ListingSearchUtils.normalizeText('  СҮТ  '), 'сүт');
    });

    test('matches all search words regardless of their order', () {
      expect(
        ListingSearchUtils.matchesQuery('Samsung S23', ['Galaxy S23', 'Samsung phone']),
        isTrue,
      );
      expect(
        ListingSearchUtils.matchesQuery('Samsung missing', ['Samsung Galaxy S23']),
        isFalse,
      );
      expect(ListingSearchUtils.matchesQuery('  ', ['any listing']), isTrue);
    });

    test('normalizes Kyrgyz phone numbers with country code and trunk zero', () {
      expect(ListingSearchUtils.normalizePhone('+996 555 123 456'), '555123456');
      expect(ListingSearchUtils.normalizePhone('0555-123-456'), '555123456');
      expect(ListingSearchUtils.normalizePhone('555 123 456'), '555123456');
    });

    test('parses decimal and thousands separators safely', () {
      expect(ListingSearchUtils.parsePrice('1 250'), 1250);
      expect(ListingSearchUtils.parsePrice('1,250.50'), 1250.50);
      expect(ListingSearchUtils.parsePrice('1.250,50'), 1250.50);
      expect(ListingSearchUtils.parsePrice('250,5'), 250.5);
      expect(ListingSearchUtils.parsePrice('1 250,50'), 1250.5);
      expect(ListingSearchUtils.parsePrice('1,250.50 KGS'), 1250.5);
      expect(ListingSearchUtils.parsePrice('  99.99  '), 99.99);
    });

    test('parses formatted prices into safe numeric values for database storage', () {
      expect(ListingSearchUtils.parsePrice('1 250,50'), 1250.5);
      expect(ListingSearchUtils.parsePrice('12,500'), 12500);
      expect(ListingSearchUtils.parsePrice('2.500,75'), 2500.75);
    });

    test('rejects empty, malformed and negative prices', () {
      expect(ListingSearchUtils.parsePrice(''), isNull);
      expect(ListingSearchUtils.parsePrice('—'), isNull);
      expect(ListingSearchUtils.parsePrice('-250'), isNull);
    });

    test('formats prices with grouped thousands and localized decimals', () {
      expect(ListingSearchUtils.formatPrice('125000'), '125 000');
      expect(ListingSearchUtils.formatPrice('1250.5'), '1 250,5');
      expect(ListingSearchUtils.formatPrice('1.250,50'), '1 250,5');
      expect(ListingSearchUtils.formatPrice('99'), '99');
      expect(ListingSearchUtils.formatPrice('—'), '—');
    });

    test('groups KGS and USD instead of comparing unlike currencies', () {
      expect(ListingSearchUtils.currencyGroup('KGS'), lessThan(ListingSearchUtils.currencyGroup('USD')));
      expect(ListingSearchUtils.currencyGroup('USD'), lessThan(ListingSearchUtils.currencyGroup('EUR')));
    });
  });
}
