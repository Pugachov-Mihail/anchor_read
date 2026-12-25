/// A normalized token paired with its exact UTF-16 character span in source text.
class NormalizedToken {
  const NormalizedToken({
    required this.raw,
    required this.stem,
    required this.start,
    required this.end,
  });

  final String raw;
  final String stem;
  final int start;
  final int end;
}

/// Lightweight Russian and English text normalizer and suffix stemmer.
///
/// Designed for pure-Dart Level-0 heuristics and FTS5 token normalization
/// without external NLP dependencies.
class RuEnNormalizer {
  const RuEnNormalizer._();

  static final RegExp _tokenRegex = RegExp(r'[a-zA-Zа-яА-ЯёЁ0-9]+');
  static final RegExp _cyrillicOnlyRegex = RegExp(r'^[а-я]+$');
  static final RegExp _latinOnlyRegex = RegExp(r'^[a-z]+$');

  static const int _minStemLength = 3;

  static const Set<String> _ruStopwords = {
    'и', 'в', 'во', 'не', 'что', 'он', 'на', 'я', 'с', 'со', 'как', 'а', 'то',
    'все', 'она', 'так', 'его', 'но', 'да', 'ты', 'к', 'у', 'же', 'вы', 'за',
    'бы', 'по', 'только', 'ее', 'мне', 'было', 'вот', 'от', 'меня', 'еще',
    'нет', 'о', 'из', 'ему', 'теперь', 'когда', 'даже', 'ну', 'вдруг', 'ли',
    'если', 'уже', 'или', 'ни', 'быть', 'был', 'него', 'до', 'вас', 'нибудь',
    'опять', 'уж', 'вам', 'ведь', 'там', 'потом', 'себя', 'ничего', 'ей',
    'может', 'они', 'тут', 'где', 'есть', 'надо', 'ней', 'для', 'мы', 'тебя',
    'их', 'чем', 'была', 'сам', 'чтоб', 'без', 'будто', 'чего', 'раз', 'тоже',
    'себе', 'под', 'будет', 'ж', 'тогда', 'кто', 'этот', 'того', 'потому',
    'этого', 'какой', 'совсем', 'ним', 'здесь', 'этом', 'один', 'почти', 'мой',
    'тем', 'чтобы', 'нее', 'кажется', 'сейчас', 'были', 'куда', 'зачем',
    'всех', 'никогда', 'можно', 'при', 'наконец', 'два', 'об', 'другой',
    'хоть', 'после', 'над', 'больше', 'тот', 'через', 'эти', 'нас', 'про',
    'всего', 'них', 'какая', 'много', 'разве', 'три', 'эту', 'моя', 'впрочем',
    'хорошо', 'свою', 'этой', 'перед', 'иногда', 'лучше', 'чуть', 'том',
    'нельзя', 'такой', 'им', 'более', 'всегда', 'конечно', 'всю', 'между',
    'это', 'либо', 'также',
  };

  static const Set<String> _enStopwords = {
    'the', 'a', 'an', 'is', 'are', 'was', 'were', 'be', 'been', 'being',
    'have', 'has', 'had', 'do', 'does', 'did', 'will', 'would', 'shall',
    'should', 'can', 'could', 'may', 'might', 'must', 'and', 'or', 'but',
    'if', 'of', 'at', 'by', 'for', 'with', 'about', 'against', 'between',
    'into', 'through', 'during', 'before', 'after', 'above', 'below', 'to',
    'from', 'up', 'down', 'in', 'out', 'on', 'off', 'over', 'under', 'again',
    'further', 'then', 'once', 'here', 'there', 'when', 'where', 'why', 'how',
    'all', 'any', 'both', 'each', 'few', 'more', 'most', 'other', 'some',
    'such', 'no', 'nor', 'not', 'only', 'own', 'same', 'so', 'than', 'too',
    'very', 'just', 'now', 'it', 'its', 'this', 'that', 'these', 'those',
    'as', 'we', 'they', 'you', 'he', 'she',
  };

  static const List<String> _ruReflexiveSuffixes = ['ться', 'тся', 'сь', 'ся'];

  // Ordered longest-first so compound case endings are removed before shorter ones.
  static const List<String> _ruInflectionSuffixes = [
    'иями', 'ями', 'ами', 'иям', 'иях', 'ием', 'ией', 'ого', 'его', 'ому',
    'ему', 'ыми', 'ими', 'ать', 'ять', 'еть', 'ить', 'ыть', 'уть', 'оть',
    'еют', 'ают', 'яют', 'ите', 'ете', 'ишь', 'ешь', 'ала', 'али', 'ало',
    'ила', 'или', 'ило', 'ела', 'ели', 'ело', 'ия', 'ии', 'ию', 'ий', 'ие',
    'ья', 'ье', 'ью', 'ов', 'ев', 'ей', 'ам', 'ям', 'ах', 'ях', 'ом', 'ем',
    'ой', 'ая', 'яя', 'ое', 'ее', 'ый', 'ые', 'ых', 'их', 'ым', 'им', 'ую',
    'юю', 'ут', 'ют', 'ат', 'ят', 'ет', 'ит', 'ла', 'ло', 'ли', 'а', 'я',
    'у', 'ю', 'ы', 'и', 'е', 'о', 'ь',
  ];

  static const List<String> _enSuffixes = [
    'ations', 'ation', 'ments', 'ment', 'ness', 'ings', 'ing', 'ied', 'ies',
    'ed', 'es', 'ly', 's',
  ];

  /// Normalizes and tokenizes [text], retaining exact original character spans.
  static List<NormalizedToken> tokenizeWithSpans(
    String text, {
    bool removeStopwords = true,
  }) {
    if (text.isEmpty) {
      return const [];
    }
    final tokens = <NormalizedToken>[];
    for (final match in _tokenRegex.allMatches(text)) {
      final raw = match.group(0)!;
      final normalized = raw.toLowerCase().replaceAll('ё', 'е');
      if (removeStopwords && isStopword(normalized)) {
        continue;
      }
      final stem = stemWord(normalized);
      if (stem.isEmpty) {
        continue;
      }
      tokens.add(
        NormalizedToken(
          raw: normalized,
          stem: stem,
          start: match.start,
          end: match.end,
        ),
      );
    }
    return tokens;
  }

  /// Extracts normalized token stems from [text].
  static List<String> normalizeTokens(
    String text, {
    bool removeStopwords = true,
  }) {
    return tokenizeWithSpans(text, removeStopwords: removeStopwords)
        .map((token) => token.stem)
        .toList(growable: false);
  }

  /// Joins normalized token stems into a space-delimited FTS5 index string.
  static String normalizeToText(
    String text, {
    bool removeStopwords = true,
  }) {
    return normalizeTokens(text, removeStopwords: removeStopwords).join(' ');
  }

  static bool isStopword(String lowerWord) {
    return _ruStopwords.contains(lowerWord) || _enStopwords.contains(lowerWord);
  }

  /// Applies lightweight RU/EN suffix stripping while preserving short stems.
  static String stemWord(String input) {
    final word = input.toLowerCase().replaceAll('ё', 'е').trim();
    if (word.length <= _minStemLength) {
      return word;
    }
    if (_cyrillicOnlyRegex.hasMatch(word)) {
      return _stemRussian(word);
    }
    if (_latinOnlyRegex.hasMatch(word)) {
      return _stemEnglish(word);
    }
    // Mixed alphanumeric / bilingual tokens are preserved without stripping.
    return word;
  }

  static String _stemRussian(String word) {
    var current = word;
    for (final suffix in _ruReflexiveSuffixes) {
      if (current.endsWith(suffix) &&
          current.length - suffix.length >= _minStemLength + 1) {
        current = current.substring(0, current.length - suffix.length);
        break;
      }
    }
    for (final suffix in _ruInflectionSuffixes) {
      if (current.endsWith(suffix) &&
          current.length - suffix.length >= _minStemLength) {
        return current.substring(0, current.length - suffix.length);
      }
    }
    return current;
  }

  static String _stemEnglish(String word) {
    if (word.endsWith('ss')) {
      return word;
    }
    for (final suffix in _enSuffixes) {
      if (word.endsWith(suffix) &&
          word.length - suffix.length >= _minStemLength) {
        if (suffix == 'ies' || suffix == 'ied') {
          return '${word.substring(0, word.length - 3)}y';
        }
        return word.substring(0, word.length - suffix.length);
      }
    }
    return word;
  }
}
