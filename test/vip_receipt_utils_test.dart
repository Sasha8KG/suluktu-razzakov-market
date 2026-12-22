import 'package:flutter_test/flutter_test.dart';
import 'package:suluktu_razzakov_market/core/utils/vip_receipt_utils.dart';

void main() {
  group('VipReceiptUtils', () {
    test('accepts supported image and PDF receipts', () {
      for (final name in ['receipt.jpg', 'receipt.jpeg', 'receipt.png', 'receipt.webp', 'receipt.pdf']) {
        expect(VipReceiptUtils.validationError(name, 1024), isNull);
      }
    });
    test('rejects unsupported extensions and files without extensions', () {
      expect(VipReceiptUtils.validationError('receipt.exe', 1024), 'type');
      expect(VipReceiptUtils.validationError('receipt', 1024), 'type');
    });
    test('enforces 10 MB limit and rejects empty files', () {
      expect(VipReceiptUtils.validationError('receipt.pdf', 0), 'size');
      expect(VipReceiptUtils.validationError('receipt.pdf', VipReceiptUtils.maxBytes + 1), 'size');
      expect(VipReceiptUtils.validationError('receipt.pdf', VipReceiptUtils.maxBytes), isNull);
    });
    test('sets correct MIME type for supported formats', () {
      expect(VipReceiptUtils.contentTypeFor('pdf'), 'application/pdf');
      expect(VipReceiptUtils.contentTypeFor('png'), 'image/png');
      expect(VipReceiptUtils.contentTypeFor('webp'), 'image/webp');
      expect(VipReceiptUtils.contentTypeFor('jpg'), 'image/jpeg');
    });
  });
}
