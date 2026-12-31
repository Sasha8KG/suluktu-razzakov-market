class ChatMessageUtils {
  static bool canRateSeller(
    Iterable<Map<String, dynamic>> messages,
    String sellerId,
  ) => messages.any((message) => message['sender_id'] == sellerId);

  static String formatTimestamp(dynamic rawDate, {DateTime? now}) {
    final date = DateTime.tryParse(rawDate?.toString() ?? '')?.toLocal();
    if (date == null) return '';
    final current = now ?? DateTime.now();
    final time = '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    final sameDay = date.year == current.year &&
        date.month == current.month &&
        date.day == current.day;
    if (sameDay) return time;
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day.$month.${date.year} $time';
  }

  static double bubbleMaxWidth(double screenWidth) =>
      (screenWidth * 0.72).clamp(120.0, 420.0).toDouble();
}
