import 'package:flutter_test/flutter_test.dart';
import 'package:suluktu_razzakov_market/core/utils/chat_message_utils.dart';

void main() {
  group('ChatMessageUtils.formatTimestamp', () {
    final now = DateTime(2026, 12, 22, 12, 30);

    test('shows only time for messages from today', () {
      expect(ChatMessageUtils.formatTimestamp('2026-12-22T08:05:00', now: now), '08:05');
    });

    test('shows date and time for older messages', () {
      expect(ChatMessageUtils.formatTimestamp('2026-12-20T08:05:00', now: now), '20.12.2026 08:05');
    });

    test('returns empty text for invalid timestamps', () {
      expect(ChatMessageUtils.formatTimestamp('not-a-date', now: now), '');
    });
  });

  test('chat bubbles scale with screen width and stay bounded', () {
    expect(ChatMessageUtils.bubbleMaxWidth(320), closeTo(230.4, 0.01));
    expect(ChatMessageUtils.bubbleMaxWidth(1200), 420);
    expect(ChatMessageUtils.bubbleMaxWidth(100), 120);
  });

  group('ChatMessageUtils.canRateSeller', () {
    test('allows rating after the seller has replied', () {
      expect(
        ChatMessageUtils.canRateSeller([
          {'sender_id': 'buyer-1'},
          {'sender_id': 'seller-1'},
        ], 'seller-1'),
        isTrue,
      );
    });

    test('does not allow rating before a seller reply', () {
      expect(
        ChatMessageUtils.canRateSeller([
          {'sender_id': 'buyer-1'},
        ], 'seller-1'),
        isFalse,
      );
    });

    test('does not mistake another participant for the seller', () {
      expect(
        ChatMessageUtils.canRateSeller([
          {'sender_id': 'buyer-1'},
          {'sender_id': 'other-user'},
        ], 'seller-1'),
        isFalse,
      );
    });
  });

}
