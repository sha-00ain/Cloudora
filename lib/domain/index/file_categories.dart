/// Coarse file type used for filtering and smart collections.
enum FileCategory { image, video, audio, document, archive, other }

const Map<FileCategory, List<String>> categoryExtensions = {
  FileCategory.image: [
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'bmp',
    'heic',
    'heif',
    'svg',
    'tif',
    'tiff', //
  ],
  FileCategory.video: ['mp4', 'mkv', 'mov', 'avi', 'webm', 'm4v', 'wmv', '3gp'],
  FileCategory.audio: [
    'mp3',
    'wav',
    'flac',
    'ogg',
    'oga',
    'opus',
    'm4a',
    'aac',
    'wma',
  ],
  FileCategory.document: [
    'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'odt', 'ods', 'odp', //
    'txt', 'md', 'rtf', 'csv', 'epub', 'json', 'xml', 'html', 'log', //
  ],
  FileCategory.archive: ['zip', 'rar', '7z', 'tar', 'gz', 'bz2', 'xz', 'tgz'],
};

/// Lower-case extension without the dot, or `''`.
String extensionOf(String name) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return '';
  return name.substring(dot + 1).toLowerCase();
}

/// Decides the category from the MIME type first, then the extension.
FileCategory categoryOf(String name, String mimeType) {
  final mime = mimeType.toLowerCase();
  if (mime.startsWith('image/')) return FileCategory.image;
  if (mime.startsWith('video/')) return FileCategory.video;
  if (mime.startsWith('audio/')) return FileCategory.audio;
  final ext = extensionOf(name);
  for (final entry in categoryExtensions.entries) {
    if (entry.value.contains(ext)) return entry.key;
  }
  if (mime == 'application/pdf' || mime.startsWith('text/')) {
    return FileCategory.document;
  }
  if (mime == 'application/zip' || mime.contains('compressed')) {
    return FileCategory.archive;
  }
  return FileCategory.other;
}
