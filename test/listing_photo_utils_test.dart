import 'package:flutter_test/flutter_test.dart';
import 'package:suluktu_razzakov_market/core/utils/listing_photo_utils.dart';

void main() {
  group('ListingPhotoUtils', () {
    test('detects image MIME types from the selected file extension', () {
      expect(ListingPhotoUtils.contentTypeFor('photo.png', null), 'image/png');
      expect(ListingPhotoUtils.contentTypeFor('photo.webp', null), 'image/webp');
      expect(ListingPhotoUtils.contentTypeFor('photo.jpg', null), 'image/jpeg');
    });

    test('uses a supported MIME type when the picker provides one', () {
      expect(ListingPhotoUtils.extensionFor('photo.bin', 'image/png'), 'png');
      expect(ListingPhotoUtils.contentTypeFor('photo.bin', 'image/webp'), 'image/webp');
    });

    test('falls back to JPEG for unknown or unsafe extensions', () {
      expect(ListingPhotoUtils.extensionFor('photo.exe', null), 'jpg');
      expect(ListingPhotoUtils.contentTypeFor('photo.exe', null), 'image/jpeg');
    });

    test('extracts only the object path from a public listing photo URL', () {
      expect(
        ListingPhotoUtils.storagePathFromPublicUrl(
          'https://example.supabase.co/storage/v1/object/public/listing-photos/user-1/listing-2/photo%20one.png',
        ),
        'user-1/listing-2/photo one.png',
      );
    });

    test('returns unique storage paths and ignores invalid URLs', () {
      const url = 'https://example.supabase.co/storage/v1/object/public/listing-photos/user-1/listing-2/photo.jpg';
      expect(
        ListingPhotoUtils.storagePathsFromPublicUrls([url, url, 'javascript:alert(1)']),
        ['user-1/listing-2/photo.jpg'],
      );
    });

    test('rejects URLs that do not point to the listing photos bucket', () {
      expect(
        ListingPhotoUtils.storagePathFromPublicUrl(
          'https://example.com/storage/v1/object/public/other-bucket/photo.jpg',
        ),
        isNull,
      );
      expect(ListingPhotoUtils.storagePathFromPublicUrl('not a url'), isNull);
    });
  });
}
