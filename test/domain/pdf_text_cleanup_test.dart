import 'package:anchor_read/domain/pdf/pdf_text_cleanup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const cleanup = PdfTextCleanup();

  group('PdfTextCleanup', () {
    test('merges soft hyphens before stripping standalone soft hyphens', () {
      final result = cleanup.clean('сло\u00AD\nво и при\u00ADмер');
      expect(result.cleanedText, 'слово и пример');
      expect(result.hyphenBreaksFixed, 1);
    });

    test('merges Cyrillic and Latin word hyphenations with optional spaces and typographic hyphens', () {
      final res1 = cleanup.clean('слово- \nпродолжение');
      expect(res1.cleanedText, 'словопродолжение');
      expect(res1.hyphenBreaksFixed, 1);

      final res2 = cleanup.clean(
        'архи\u2010\nтектура и per\u2011  \nformance',
      );
      expect(res2.cleanedText, 'архитектура и performance');
      expect(res2.hyphenBreaksFixed, 2);

      final preserved = cleanup.clean(
        'слово- \nпродолжение',
        mergeHyphenations: false,
      );
      expect(preserved.cleanedText, contains('слово-'));
      expect(preserved.hyphenBreaksFixed, 0);
    });

    test('replaces ligatures and NBSP cleanly', () {
      final result = cleanup.clean(
        'conﬁgure ﬂow eﬀect oﬃce baﬄe\u00A0test',
      );
      expect(result.cleanedText, 'configure flow effect office baffle test');
      expect(result.ligaturesFixed, 5);
    });

    test('joins intra-paragraph line wraps while preserving blank lines, lists, headings, and quotes', () {
      const raw = 'Первая строка абзаца\r\n'
          'вторая строка абзаца\r\n\r\n'
          '# Подзаголовок\r\n'
          '- Первый пункт\r\n'
          '1. Второй пункт\r\n'
          '> Цитата на полях\r\n'
          'Обычный текст после цитаты\r\n'
          'продолжается здесь.';

      final result = cleanup.clean(raw);
      expect(
        result.cleanedText,
        'Первая строка абзаца вторая строка абзаца\n\n'
        '# Подзаголовок\n\n'
        '- Первый пункт\n\n'
        '1. Второй пункт\n\n'
        '> Цитата на полях\n\n'
        'Обычный текст после цитаты продолжается здесь.',
      );
      expect(result.lineWrapsJoined, 2);
    });

    test('handles PDFium STX (\\u0002) strictly before C0 cleanup for both merge flags', () {
      final merged = cleanup.clean('обяза\u0002тельно и по\u0002нятиями и сло\u0002\nво');
      expect(merged.cleanedText, 'обязательно и понятиями и слово');
      expect(merged.hyphenBreaksFixed, 3);

      final preserved = cleanup.clean(
        'обяза\u0002тельно и сло\u0002\nво',
        mergeHyphenations: false,
      );
      expect(preserved.cleanedText, 'обяза-тельно и сло- во');
      expect(preserved.hyphenBreaksFixed, 0);
    });

    test('joins CP1251 not-sign (¬) hyphenations while leaving compact math a¬b intact', () {
      final mixed = cleanup.clean(
        'кто приоб¬ \r\nретал акции и ПРИОБ¬\nРЕТАЛ облигации, а также приоб¬ретал, но формула a¬b и ¬A',
      );
      expect(
        mixed.cleanedText,
        'кто приобретал акции и ПРИОБРЕТАЛ облигации, а также приобретал, но формула a¬b и ¬A',
      );
      expect(mixed.hyphenBreaksFixed, 3);
    });

    test('strips other C0 control bytes and is idempotent on repeat passes', () {
      const messy = 'чис\u0007тый \u0001текст\u000B\r\nследую-\nщая строка';
      final first = cleanup.clean(messy);
      expect(first.cleanedText, 'чистый текст следующая строка');

      final second = cleanup.clean(first.cleanedText);
      expect(second.cleanedText, first.cleanedText);
      expect(second.hyphenBreaksFixed, 0);
      expect(second.ligaturesFixed, 0);
      expect(second.lineWrapsJoined, 0);
    });

    test('detects and explicitly repairs Latin-1/Win1252 CP1251 mojibake without touching French/German', () {
      const mojibake = '«Ðàçóìíûé» — ¹1, ¨¸\u0097 Ïðèâåò!';
      expect(PdfTextCleanup.looksLikeLatin1AsCp1251(mojibake), isTrue);
      expect(
        PdfTextCleanup.looksLikeLatin1AsCp1251('über café naïve résumé déjà créée'),
        isFalse,
      );

      // Default clean leaves mojibake unchanged unless opted in explicitly.
      final unchanged = cleanup.clean(mojibake);
      expect(unchanged.cleanedText, mojibake);

      final repaired = cleanup.clean(mojibake, repairLatin1Mojibake: true);
      expect(repaired.cleanedText, '«Разумный» — №1, Ёё— Привет!');
    });
  });
}
