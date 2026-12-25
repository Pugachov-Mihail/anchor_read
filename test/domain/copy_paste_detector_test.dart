import 'package:anchor_read/domain/entities/capture.dart';
import 'package:anchor_read/domain/heuristics/copy_paste_detector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const detector = CopyPasteDetector();

  Capture makeCapture(String id, String text) {
    return Capture(
      id: id,
      chapterId: 'ch-1',
      kind: CaptureKind.definition,
      text: text,
      marginCue: 'ключевой термин',
      status: CaptureStatus.inbox,
      createdAt: DateTime.utc(2026, 12, 1),
    );
  }

  group('CopyPasteDetector', () {
    test('flags copied Russian phrase from saved capture', () {
      final captures = [
        makeCapture(
          'cap-1',
          'MVCC хранит версии строк: каждая транзакция читает согласованный снимок состояния на момент старта.',
        ),
      ];

      const copiedReflection =
          'Система работает так: каждая транзакция читает согласованный снимок состояния на момент старта.';

      final result = detector.analyze(
        reflectionText: copiedReflection,
        captures: captures,
      );

      expect(result.overlapRatio, greaterThanOrEqualTo(0.45));
      expect(result.isOverThreshold, isTrue);
      expect(result.warningMessage, isNotNull);
      expect(result.matchedSpans, isNotEmpty);

      for (final span in result.matchedSpans) {
        expect(span.start, greaterThanOrEqualTo(0));
        expect(span.end, lessThanOrEqualTo(copiedReflection.length));
        expect(
          copiedReflection.substring(span.start, span.end),
          span.matchedText,
        );
      }
    });

    test('stays below threshold for genuine paraphrase with shared domain nouns', () {
      final captures = [
        makeCapture(
          'cap-1',
          'MVCC хранит версии строк: каждая транзакция читает снимок состояния на момент старта.',
        ),
      ];

      const ownWordsReflection =
          'Чтобы отчёты не мешали новым заказам, база оставляет старую копию данных для читателей, пока пишущий поток создаёт обновлённую запись отдельно.';

      final result = detector.analyze(
        reflectionText: ownWordsReflection,
        captures: captures,
      );

      expect(result.overlapRatio, lessThan(0.45));
      expect(result.isOverThreshold, isFalse);
      expect(result.warningMessage, isNull);
    });

    test('handles punctuation, line breaks, and Cyrillic without RangeError', () {
      final captures = [
        makeCapture('cap-2', 'Отказ узла — не повод останавливать чтение.'),
      ];
      const reflection = '...\n\nОтказ узла — не повод останавливать чтение!\n';

      final result = detector.analyze(
        reflectionText: reflection,
        captures: captures,
      );

      expect(result.isOverThreshold, isTrue);
      for (final span in result.matchedSpans) {
        expect(
          () => reflection.substring(span.start, span.end),
          returnsNormally,
        );
      }
    });

    test('handles long 8-word copied phrase and emoji without overlapping or surrogate errors', () {
      final captures = [
        makeCapture(
          'cap-long',
          'Многоверсионное управление конкурентным доступом позволяет каждой активной транзакции читать собственный снимок.',
        ),
      ];
      const reflection =
          '🧠 На практике многоверсионное управление конкурентным доступом позволяет каждой активной транзакции читать собственный снимок базы!';

      final result = detector.analyze(
        reflectionText: reflection,
        captures: captures,
      );

      expect(result.isOverThreshold, isTrue);
      expect(result.matchedSpans, isNotEmpty);
      for (var i = 0; i < result.matchedSpans.length; i++) {
        final span = result.matchedSpans[i];
        expect(span.start, greaterThanOrEqualTo(0));
        expect(span.end, lessThanOrEqualTo(reflection.length));
        expect(reflection.substring(span.start, span.end), span.matchedText);
        if (i > 0) {
          expect(span.start, greaterThanOrEqualTo(result.matchedSpans[i - 1].end));
        }
      }
    });
  });
}
