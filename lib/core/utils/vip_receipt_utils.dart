class VipReceiptUtils {
  const VipReceiptUtils._();

  static const int maxBytes = 10 * 1024 * 1024;
  static const Set<String> allowedExtensions = {'jpg', 'jpeg', 'png', 'webp', 'pdf'};

  static String extensionFor(String fileName) {
    final dot = fileName.lastIndexOf('.');
    if (dot < 0 || dot == fileName.length - 1) return '';
    return fileName.substring(dot + 1).toLowerCase();
  }

  static String? validationError(String fileName, int sizeBytes) {
    if (!allowedExtensions.contains(extensionFor(fileName))) return 'type';
    if (sizeBytes <= 0 || sizeBytes > maxBytes) return 'size';
    return null;
  }

  static String contentTypeFor(String extension) {
    switch (extension.toLowerCase()) {
      case 'pdf': return 'application/pdf';
      case 'png': return 'image/png';
      case 'webp': return 'image/webp';
      default: return 'image/jpeg';
    }
  }
}
