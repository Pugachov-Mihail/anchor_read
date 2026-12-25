/// Generates filesystem-safe ASCII slugs from Cyrillic and Latin titles
/// with a short ID suffix to prevent collisions and preserve identity on rename.
class SlugGenerator {
  const SlugGenerator._();

  static const Map<String, String> _translitMap = {
    'а': 'a',
    'б': 'b',
    'в': 'v',
    'г': 'g',
    'д': 'd',
    'е': 'e',
    'ё': 'yo',
    'ж': 'zh',
    'з': 'z',
    'и': 'i',
    'й': 'y',
    'к': 'k',
    'л': 'l',
    'м': 'm',
    'н': 'n',
    'о': 'o',
    'п': 'p',
    'р': 'r',
    'с': 's',
    'т': 't',
    'у': 'u',
    'ф': 'f',
    'х': 'kh',
    'ц': 'ts',
    'ч': 'ch',
    'ш': 'sh',
    'щ': 'shch',
    'ъ': '',
    'ы': 'y',
    'ь': '',
    'э': 'e',
    'ю': 'yu',
    'я': 'ya',
  };

  /// Produces a base slug without ID suffix.
  static String slugify(String title, {int maxLength = 48}) {
    final lower = title.toLowerCase().trim();
    final buffer = StringBuffer();
    for (final rune in lower.runes) {
      final char = String.fromCharCode(rune);
      if (_translitMap.containsKey(char)) {
        buffer.write(_translitMap[char]);
      } else if ((rune >= 97 && rune <= 122) || (rune >= 48 && rune <= 57)) {
        buffer.write(char);
      } else {
        buffer.write('-');
      }
    }
    var collapsed = buffer
        .toString()
        .replaceAll(RegExp(r'-+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    if (collapsed.isEmpty) {
      collapsed = 'item';
    }
    if (collapsed.length > maxLength) {
      collapsed = collapsed
          .substring(0, maxLength)
          .replaceAll(RegExp(r'-+$'), '');
      if (collapsed.isEmpty) {
        collapsed = 'item';
      }
    }
    return collapsed;
  }

  /// Extracts a short safe suffix from an entity [id].
  static String shortIdSuffix(String id) {
    final sanitized = id
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9-]+'), '-')
        .replaceAll(RegExp(r'-+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    if (sanitized.isEmpty) {
      return 'id';
    }
    if (sanitized.length <= 12) {
      return sanitized;
    }
    return sanitized.substring(sanitized.length - 12);
  }

  /// Produces a collision-free filename stem `<slug>--<shortId>`.
  static String fileSlug(String title, String id) {
    return '${slugify(title)}--${shortIdSuffix(id)}';
  }
}
