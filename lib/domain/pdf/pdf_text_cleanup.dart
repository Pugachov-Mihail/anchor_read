/// Result of deterministic Level-0 cleanup of extracted PDF page text.
class PdfTextCleanupResult {
  const PdfTextCleanupResult({
    required this.cleanedText,
    required this.hyphenBreaksFixed,
    required this.ligaturesFixed,
    required this.lineWrapsJoined,
  });

  final String cleanedText;
  final int hyphenBreaksFixed;
  final int ligaturesFixed;
  final int lineWrapsJoined;
}

/// Pure-Dart text normalizer tailored for academic and technical PDF extracts
/// (Russian & English line wraps, soft/hard hyphens, PDFium `\u0002`, CP1251 `¬`,
/// ligatures, NBSP, optional explicit Latin-1/CP1251 mojibake decoding).
class PdfTextCleanup {
  const PdfTextCleanup();

  static final RegExp _stxBreakRegex = RegExp(
    r'([a-zA-Zа-яА-ЯёЁ])\u0002[ \t]*(?:\n[ \t]*)?([a-zA-Zа-яА-ЯёЁ])',
  );
  static final RegExp _stxTrailingRegex = RegExp(r'([a-zA-Zа-яА-ЯёЁ])\u0002');
  static final RegExp _c0ControlExceptTabNlRegex = RegExp(
    r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]',
  );
  static final RegExp _softHyphenBreakRegex = RegExp(r'\u00AD[ \t]*\n[ \t]*');
  static final RegExp _notSignLineBreakRegex = RegExp(
    r'([a-zA-Zа-яА-ЯёЁ])\u00AC[ \t]*\n[ \t]*([a-zA-Zа-яА-ЯёЁ])',
  );
  static final RegExp _notSignInlineRegex = RegExp(
    r'([a-zA-Zа-яА-ЯёЁ]{2,})\u00AC[ \t]*([a-zA-Zа-яА-ЯёЁ])',
  );
  static final RegExp _hyphenBreakRegex = RegExp(
    r'([a-zA-Zа-яА-ЯёЁ])[-\u2010\u2011][ \t]*\n[ \t]*([a-zа-яё])',
  );
  static final RegExp _latin1MojibakeRunRegex = RegExp(
    r'[\u00C0-\u00FF\u00A8\u00B8]{4,}',
  );
  static final RegExp _listLineRegex = RegExp(
    r'^(?:[-*•—]|\d+[.)])\s+',
  );
  static final RegExp _markdownHeadingRegex = RegExp(r'^#{1,6}(?:\s|$)');
  static final RegExp _blockquoteRegex = RegExp(r'^>');

  static const Map<String, String> _ligatures = {
    'ﬁ': 'fi',
    'ﬂ': 'fl',
    'ﬀ': 'ff',
    'ﬃ': 'ffi',
    'ﬄ': 'ffl',
  };

  /// C1 bytes (`0x80..0x9F`) mapped to Unicode CP1251 equivalents ONLY when passed
  /// through as raw `0x0080..0x009F` control codepoints (not Win-1252 typography
  /// like `—`/`–`/`•`/`…`, which stay intact).
  static const Map<int, int> _rawC1ToCp1251Unicode = {
    0x0080: 0x0402,
    0x0081: 0x0403,
    0x0082: 0x201A,
    0x0083: 0x0453,
    0x0084: 0x201E,
    0x0085: 0x2026,
    0x0086: 0x2020,
    0x0087: 0x2021,
    0x0088: 0x20AC,
    0x0089: 0x2030,
    0x008A: 0x0409,
    0x008B: 0x2039,
    0x008C: 0x040A,
    0x008D: 0x040C,
    0x008E: 0x040B,
    0x008F: 0x040F,
    0x0090: 0x0452,
    0x0091: 0x2018,
    0x0092: 0x2019,
    0x0093: 0x201C,
    0x0094: 0x201D,
    0x0095: 0x2022,
    0x0096: 0x2013,
    0x0097: 0x2014,
    0x0099: 0x2122,
    0x009A: 0x0459,
    0x009B: 0x203A,
    0x009C: 0x045A,
    0x009D: 0x045C,
    0x009E: 0x045B,
    0x009F: 0x045F,
  };

  /// Detects consecutive runs of 4+ Latin-1 Supplement letters typical of
  /// CP1251-decoded-as-WinAnsi/Latin-1 Cyrillic text (`Ïðèâåò`), avoiding false
  /// positives on German/French diacritics (`über`, `café`, `créée`).
  static bool looksLikeLatin1AsCp1251(String text) {
    if (text.isEmpty) return false;
    return _latin1MojibakeRunRegex.hasMatch(text);
  }

  /// Explicitly decodes Latin-1 / WinAnsi mojibake characters (`0xC0..0xFF`,
  /// `0xA8`/`Ё`, `0xB8`/`ё`, `0xB9`/`№`, raw C1 `0x80..0x9F`) back to Unicode
  /// Cyrillic while keeping shared Win-1252/CP1251 typography (`—`, `–`, `«`,
  /// `»`, `•`, `…`) untouched.
  static String repairLatin1AsCp1251(String text) {
    if (text.isEmpty) return '';
    final out = StringBuffer();
    for (final rune in text.runes) {
      if (rune >= 0x00C0 && rune <= 0x00FF) {
        out.writeCharCode(rune + 0x0350);
      } else if (rune == 0x00A8) {
        out.writeCharCode(0x0401);
      } else if (rune == 0x00B8) {
        out.writeCharCode(0x0451);
      } else if (rune == 0x00B9) {
        out.writeCharCode(0x2116);
      } else if (_rawC1ToCp1251Unicode.containsKey(rune)) {
        out.writeCharCode(_rawC1ToCp1251Unicode[rune]!);
      } else {
        out.writeCharCode(rune);
      }
    }
    return out.toString();
  }

  PdfTextCleanupResult clean(
    String rawText, {
    bool mergeHyphenations = true,
    bool repairLatin1Mojibake = false,
  }) {
    if (rawText.isEmpty) {
      return const PdfTextCleanupResult(
        cleanedText: '',
        hyphenBreaksFixed: 0,
        ligaturesFixed: 0,
        lineWrapsJoined: 0,
      );
    }

    var text = repairLatin1Mojibake ? repairLatin1AsCp1251(rawText) : rawText;

    // 1. Normalize line endings, replace NBSP, and strip zero-width chars.
    text = text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('\u00A0', ' ')
        .replaceAll('\u200B', '')
        .replaceAll('\uFEFF', '');

    // 2. Process PDFium STX (\u0002) soft-hyphen sentinel STRICTLY BEFORE C0 stripping.
    var hyphenBreaksFixed = 0;
    if (mergeHyphenations) {
      text = text.replaceAllMapped(_stxBreakRegex, (match) {
        hyphenBreaksFixed++;
        return '${match.group(1)!}${match.group(2)!}';
      });
      text = text.replaceAll('\u0002', '');
    } else {
      text = text.replaceAllMapped(
        _stxTrailingRegex,
        (match) => '${match.group(1)!}-',
      );
      text = text.replaceAll('\u0002', '-');
    }

    // 3. Remove any remaining unsafe C0/DEL control bytes after handling \u0002.
    text = text.replaceAll(_c0ControlExceptTabNlRegex, '');

    // 4. Merge soft-hyphen line breaks (\u00AD) BEFORE stripping standalone \u00AD.
    text = text.replaceAllMapped(_softHyphenBreakRegex, (_) {
      hyphenBreaksFixed++;
      return '';
    });
    text = text.replaceAll('\u00AD', '');

    // 5. Merge CP1251 DTP not-sign (\u00AC, ¬) hyphenations safely without touching a¬b.
    if (mergeHyphenations) {
      text = text.replaceAllMapped(_notSignLineBreakRegex, (match) {
        hyphenBreaksFixed++;
        return '${match.group(1)!}${match.group(2)!}';
      });
      text = text.replaceAllMapped(_notSignInlineRegex, (match) {
        hyphenBreaksFixed++;
        return '${match.group(1)!}${match.group(2)!}';
      });
    }

    // 6. Replace common typographic ligatures.
    var ligaturesFixed = 0;
    for (final entry in _ligatures.entries) {
      if (text.contains(entry.key)) {
        final count = entry.key.allMatches(text).length;
        ligaturesFixed += count;
        text = text.replaceAll(entry.key, entry.value);
      }
    }

    // 7. Merge explicit word hyphenations across line breaks when enabled.
    if (mergeHyphenations) {
      text = text.replaceAllMapped(_hyphenBreakRegex, (match) {
        hyphenBreaksFixed++;
        return '${match.group(1)!}${match.group(2)!}';
      });
    }

    // 5. Rejoin intra-paragraph single line wraps while keeping blank lines,
    // list items, headings, and blockquotes intact.
    final lines = text.split('\n');
    final paragraphs = <String>[];
    final currentParagraph = StringBuffer();
    var lineWrapsJoined = 0;

    void flushParagraph() {
      if (currentParagraph.isNotEmpty) {
        paragraphs.add(currentParagraph.toString());
        currentParagraph.clear();
      }
    }

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        flushParagraph();
        continue;
      }

      final isStructuralLine = _listLineRegex.hasMatch(line) ||
          _markdownHeadingRegex.hasMatch(line) ||
          _blockquoteRegex.hasMatch(line);

      if (isStructuralLine) {
        flushParagraph();
        paragraphs.add(line);
        continue;
      }

      if (currentParagraph.isEmpty) {
        currentParagraph.write(line);
      } else {
        final prev = currentParagraph.toString();
        final prevIsStructural = _listLineRegex.hasMatch(prev) ||
            _markdownHeadingRegex.hasMatch(prev) ||
            _blockquoteRegex.hasMatch(prev);
        if (prevIsStructural) {
          flushParagraph();
          currentParagraph.write(line);
        } else {
          currentParagraph
            ..write(' ')
            ..write(line);
          lineWrapsJoined++;
        }
      }
    }
    flushParagraph();

    return PdfTextCleanupResult(
      cleanedText: paragraphs.join('\n\n'),
      hyphenBreaksFixed: hyphenBreaksFixed,
      ligaturesFixed: ligaturesFixed,
      lineWrapsJoined: lineWrapsJoined,
    );
  }
}
