import 'dart:typed_data';

enum StoredFileKind { image, pdf, other }

/// A private file fetched from Storage, ready to be shown inside the app.
class StoredFile {
  const StoredFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;

  StoredFileKind get kind {
    final byName = kindOf(name);
    if (byName != StoredFileKind.other) return byName;
    // Older records may carry a name without an extension.
    if (_startsWith(const [0x25, 0x50, 0x44, 0x46])) return StoredFileKind.pdf;
    if (_startsWith(const [0xFF, 0xD8, 0xFF]) ||
        _startsWith(const [0x89, 0x50, 0x4E, 0x47])) {
      return StoredFileKind.image;
    }
    return StoredFileKind.other;
  }

  String get contentType => contentTypeOf(name);

  bool _startsWith(List<int> signature) {
    if (bytes.length < signature.length) return false;
    for (var i = 0; i < signature.length; i++) {
      if (bytes[i] != signature[i]) return false;
    }
    return true;
  }

  static String extensionOf(String path) {
    final name = path.split('/').last;
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }

  static StoredFileKind kindOf(String path) => switch (extensionOf(path)) {
    'jpg' || 'jpeg' || 'png' || 'webp' || 'heic' => StoredFileKind.image,
    'pdf' => StoredFileKind.pdf,
    _ => StoredFileKind.other,
  };

  /// The uploaded name without the folder and the time stamp put before it.
  static String displayName(String path) =>
      path.split('/').last.replaceFirst(RegExp(r'^\d{10,}_'), '');

  static String contentTypeOf(String name) => switch (extensionOf(name)) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'webp' => 'image/webp',
    'heic' => 'image/heic',
    'pdf' => 'application/pdf',
    'doc' => 'application/msword',
    'docx' =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'mp4' => 'video/mp4',
    'mov' => 'video/quicktime',
    'mp3' => 'audio/mpeg',
    'm4a' => 'audio/mp4',
    'txt' => 'text/plain',
    _ => 'application/octet-stream',
  };
}
