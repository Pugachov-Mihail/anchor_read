import 'package:anchor_read/domain/heuristics/ru_en_normalizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RuEnNormalizer', () {
    test('normalizes Russian inflection forms to matching stems', () {
      expect(
        RuEnNormalizer.stemWord('транзакция'),
        equals(RuEnNormalizer.stemWord('транзакции')),
      );
      expect(
        RuEnNormalizer.stemWord('транзакцию'),
        equals(RuEnNormalizer.stemWord('транзакциям')),
      );
      expect(
        RuEnNormalizer.stemWord('изоляция'),
        equals(RuEnNormalizer.stemWord('изоляции')),
      );
      expect(
        RuEnNormalizer.stemWord('изоляцию'),
        equals(RuEnNormalizer.stemWord('изоляция')),
      );
      final entityStems = {
        RuEnNormalizer.stemWord('сущность'),
        RuEnNormalizer.stemWord('сущности'),
        RuEnNormalizer.stemWord('сущностям'),
        RuEnNormalizer.stemWord('сущностью'),
        RuEnNormalizer.stemWord('сущностей'),
      };
      expect(entityStems.length, 1);
    });

    test('replaces ё with е and strips stopwords', () {
      final tokens = RuEnNormalizer.normalizeTokens(
        'Ещё один надёжный расчёт в системе, но без блокировки',
      );
      expect(tokens, isNot(contains('в')));
      expect(tokens, isNot(contains('но')));
      expect(tokens, isNot(contains('без')));
      expect(tokens.any((t) => t.contains('ё')), isFalse);
      expect(tokens, contains(RuEnNormalizer.stemWord('система')));
      expect(tokens, contains(RuEnNormalizer.stemWord('блокировка')));
    });

    test('preserves short RU/EN technical terms and mixed text', () {
      final tokens = RuEnNormalizer.normalizeTokens(
        'API, SQL, MVCC, код, лог, баг и MVCC-транзакции в ACID-базах',
      );
      expect(
        tokens,
        containsAll(['api', 'sql', 'mvcc', 'код', 'лог', 'баг', 'acid']),
      );
    });

    test('keeps exact UTF-16 character offsets in tokenizeWithSpans', () {
      const text = '  Привет, «изоляция» (MVCC)! ';
      final spans = RuEnNormalizer.tokenizeWithSpans(text);
      expect(spans.length, 3);
      for (final token in spans) {
        final slice = text.substring(token.start, token.end);
        expect(slice.toLowerCase().replaceAll('ё', 'е'), token.raw);
      }
      expect(text.substring(spans[1].start, spans[1].end), 'изоляция');
      expect(text.substring(spans[2].start, spans[2].end), 'MVCC');
    });
  });
}
