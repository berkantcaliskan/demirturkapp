/// An Instagram video showing the construction progress of one project.
class ProjectVideo {
  const ProjectVideo({
    required this.id,
    required this.projectName,
    required this.title,
    required this.url,
  });

  factory ProjectVideo.fromRow(Map<String, dynamic> row) => ProjectVideo(
    id: row['id'].toString(),
    projectName: row['project_name']?.toString() ?? '',
    title: row['title']?.toString().trim() ?? '',
    url: row['instagram_url']?.toString() ?? '',
  );

  final String id;
  final String projectName;
  final String title;

  /// Always in the form returned by [normalizeInstagramVideoUrl].
  final String url;

  String get displayTitle => title.isEmpty ? 'İnşa süreci videosu' : title;
}

/// The day a post went up on Instagram, in Turkish time. The post code in the
/// link is a number whose upper bits hold the time it was created, so no access
/// to Instagram is needed. Null when the code holds no plausible date.
DateTime? instagramPostDate(String url) {
  const digits =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
  final code = RegExp('/(?:reel|p)/([A-Za-z0-9_-]{11})/').firstMatch(url)?[1];
  if (code == null) return null;
  // BigInt, because numbers on the web are exact only up to 53 bits.
  var id = BigInt.zero;
  for (final letter in code.split('')) {
    id = id * BigInt.from(64) + BigInt.from(digits.indexOf(letter));
  }
  final date = DateTime.fromMillisecondsSinceEpoch(
    (id >> 23).toInt() + 1314220021721,
    isUtc: true,
  ).add(const Duration(hours: 3));
  final tomorrow = DateTime.now().toUtc().add(const Duration(days: 1));
  return date.isAfter(tomorrow) ? null : date;
}

/// For example "28 KASIM 2026 • PROJE DURUMU".
String projectVideoLabel(String url) {
  const months = [
    'OCAK', 'ŞUBAT', 'MART', 'NİSAN', 'MAYIS', 'HAZİRAN', //
    'TEMMUZ', 'AĞUSTOS', 'EYLÜL', 'EKİM', 'KASIM', 'ARALIK',
  ];
  final date = instagramPostDate(url);
  if (date == null) return 'PROJE DURUMU';
  return '${date.day} ${months[date.month - 1]} ${date.year} • PROJE DURUMU';
}

/// Compares free-text project names without case, Turkish letters, spaces or
/// punctuation. Keep in step with public.project_key() in the database.
String projectKey(String? name) {
  const from = 'İIıĞğÜüŞşÖöÇçÂâÎîÛû';
  const to = 'iiigguussooccaaiiuu';
  final ascii = (name ?? '').split('').map((letter) {
    final index = from.indexOf(letter);
    return index < 0 ? letter : to[index];
  }).join();
  return ascii.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '');
}

/// Returns the canonical post address, or null when [input] is not a direct
/// Instagram video or post link.
String? normalizeInstagramVideoUrl(String input) {
  var text = input.trim();
  if (!text.contains('://')) text = 'https://$text';
  final uri = Uri.tryParse(text);
  if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
    return null;
  }
  if (!const {
    'instagram.com',
    'www.instagram.com',
    'm.instagram.com',
  }.contains(uri.host)) {
    return null;
  }
  // Both /reel/<code>/ and /<username>/reel/<code>/ are in use.
  final match = RegExp(
    r'^/(?:[A-Za-z0-9._]+/)?(reels?|p|tv)/([A-Za-z0-9_-]{5,64})/?$',
  ).firstMatch(uri.path);
  if (match == null || uri.path.startsWith('/share/')) return null;
  final kind = match[1]!.startsWith('reel') ? 'reel' : 'p';
  return 'https://www.instagram.com/$kind/${match[2]}/';
}
