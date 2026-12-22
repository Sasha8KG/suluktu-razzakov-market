class ListingPhotoUtils {
  const ListingPhotoUtils._();

  static String extensionFor(String fileName, String? mimeType) {
    switch (mimeType?.toLowerCase()) {
      case 'image/png':
        return 'png';
      case 'image/webp':
        return 'webp';
      case 'image/jpeg':
      case 'image/jpg':
        return 'jpg';
    }
    final name = fileName.toLowerCase();
    final dot = name.lastIndexOf('.');
    final extension = dot < 0 ? '' : name.substring(dot + 1);
    return const {'jpg', 'jpeg', 'png', 'webp'}.contains(extension)
        ? (extension == 'jpeg' ? 'jpg' : extension)
        : 'jpg';
  }

  static String contentTypeFor(String fileName, String? mimeType) {
    switch (mimeType?.toLowerCase()) {
      case 'image/png':
        return 'image/png';
      case 'image/webp':
        return 'image/webp';
      case 'image/jpeg':
      case 'image/jpg':
        return 'image/jpeg';
    }
    switch (extensionFor(fileName, null)) {
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      default:
        return 'image/jpeg';
    }
  }

  static String? storagePathFromPublicUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasAuthority || uri.scheme != 'https' && uri.scheme != 'http') {
      return null;
    }
    final segments = uri.pathSegments;
    final bucketIndex = segments.indexOf('listing-photos');
    if (bucketIndex < 0 || bucketIndex == segments.length - 1) return null;
    final path = segments.skip(bucketIndex + 1).join('/');
    return path.isEmpty ? null : path;
  }

  /// Converts public photo URLs to unique storage object paths.
  static List<String> storagePathsFromPublicUrls(Iterable<String> urls) {
    final paths = <String>{};
    for (final url in urls) {
      final path = storagePathFromPublicUrl(url);
      if (path != null) paths.add(path);
    }
    return paths.toList();
  }
}
