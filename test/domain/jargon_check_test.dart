import 'package:anchor_read/domain/entities/capture.dart';
import 'package:anchor_read/domain/entities/reflection.dart';
import 'package:anchor_read/domain/heuristics/jargon_check.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const jargonCheck = JargonCheck();

  group('JargonCheck', () {
    test('flags jargon bias when definition terms used without example', () {
      final captures = [
        Capture(
          id: 'cap-1',
          chapterId: 'ch-1',
          kind: CaptureKind.definition,
          text: 'MVCC — механизм версионирования строк для параллельного чтения.',
          marginCue: 'версионность',
          status: CaptureStatus.inbox,
          createdAt: DateTime.utc(2026, 12, 1),
        ),
      ];
      final reflection = Reflection(
        id: 'refl-1',
        chapterId: 'ch-1',
        userText: 'MVCC помогает выполнять чтение и запись одновременно.',
        overlapRatio: 0.1,
        hasOwnExample: false,
        exampleNote: '',
        preservedConstraints: true,
        explainableWithoutJargon: false,
        createdAt: DateTime.utc(2026, 12, 1),
      );

      final result = jargonCheck.evaluate(
        reflection: reflection,
        chapterAndSourceCaptures: captures,
      );

      expect(result.hasJargonBias, isTrue);
      expect(result.detectedTerms, contains('MVCC'));
      expect(result.hintMessage, isNotNull);
    });

    test('passes when concrete own example is provided', () {
      final captures = [
        Capture(
          id: 'cap-1',
          chapterId: 'ch-1',
          kind: CaptureKind.definition,
          text: 'MVCC — механизм версионирования строк для параллельного чтения.',
          marginCue: 'версионность',
          status: CaptureStatus.distilled,
          createdAt: DateTime.utc(2026, 12, 1),
        ),
      ];
      final reflection = Reflection(
        id: 'refl-1',
        chapterId: 'ch-1',
        userText: 'MVCC разделяет читателей и писателей по версиям.',
        overlapRatio: 0.1,
        hasOwnExample: true,
        exampleNote: 'Бухгалтер снимает отчёт по копии базы на утро.',
        preservedConstraints: true,
        explainableWithoutJargon: true,
        createdAt: DateTime.utc(2026, 12, 1),
      );

      final result = jargonCheck.evaluate(
        reflection: reflection,
        chapterAndSourceCaptures: captures,
      );

      expect(result.hasJargonBias, isFalse);
      expect(result.hintMessage, isNull);
    });

    test('ignores ordinary prose words in marginCue so everyday hooks do not false-trigger', () {
      final captures = [
        Capture(
          id: 'cap-2',
          chapterId: 'ch-1',
          kind: CaptureKind.definition,
          text: 'Репликация — копирование изменений журнала на резервный узел.',
          marginCue: 'важная простая мысль',
          status: CaptureStatus.inbox,
          createdAt: DateTime.utc(2026, 12, 1),
        ),
      ];
      final reflection = Reflection(
        id: 'refl-2',
        chapterId: 'ch-1',
        userText: 'Это очень важная простая мысль о сохранности данных.',
        overlapRatio: 0.05,
        hasOwnExample: false,
        exampleNote: '',
        preservedConstraints: true,
        explainableWithoutJargon: true,
        createdAt: DateTime.utc(2026, 12, 1),
      );

      final result = jargonCheck.evaluate(
        reflection: reflection,
        chapterAndSourceCaptures: captures,
      );

      expect(result.hasJargonBias, isFalse);
      expect(result.detectedTerms, isEmpty);
    });
  });
}
