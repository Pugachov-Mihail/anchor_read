import 'package:anchor_read/domain/entities/abstraction.dart';
import 'package:anchor_read/domain/entities/capture.dart';
import 'package:anchor_read/domain/entities/chapter.dart';
import 'package:anchor_read/domain/entities/entity_link.dart';
import 'package:anchor_read/domain/entities/reflection.dart';
import 'package:anchor_read/domain/heuristics/maturity_evaluator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const evaluator = MaturityEvaluator();
  final now = DateTime.utc(2026, 12, 1);

  final absBase = Abstraction(
    id: 'abs-1',
    title: 'Согласованные снимки',
    plainSummary: 'Читатель видит данные на момент начала задачи без ожидания записи.',
    boundaries: 'Не устраняет конфликт при одновременной записи одной и той же строки.',
    maturity: AbstractionMaturity.seed,
    createdAt: now,
    updatedAt: now,
  );

  final chSourceA = Chapter(
    id: 'ch-a',
    sourceId: 'src-a',
    sourceTitle: 'Источник A',
    title: 'Глава A',
    body: 'Текст',
    status: ChapterStatus.distilled,
    preQuestion: 'Зачем?',
    confidenceBefore: 3,
    createdAt: now,
    updatedAt: now,
  );

  final chSourceB = Chapter(
    id: 'ch-b',
    sourceId: 'src-b',
    sourceTitle: 'Источник B',
    title: 'Глава B',
    body: 'Текст',
    status: ChapterStatus.distilled,
    preQuestion: 'Когда ломается?',
    confidenceBefore: 3,
    createdAt: now,
    updatedAt: now,
  );

  group('MaturityEvaluator', () {
    test('returns seed when fewer than 2 links or no example', () {
      final result = evaluator.evaluate(
        abstraction: absBase,
        allLinks: [
          EntityLink(
            id: 'lnk-1',
            fromType: LinkEndpointType.chapter,
            fromId: 'ch-a',
            toType: LinkEndpointType.abstraction,
            toId: 'abs-1',
            relation: LinkRelation.supports,
            createdAt: now,
          ),
        ],
        allChapters: [chSourceA],
        allCaptures: const [],
        allReflections: const [],
      );

      expect(result.maturity, AbstractionMaturity.seed);
    });

    test('returns draft when summary and example exist from only 1 source', () {
      final result = evaluator.evaluate(
        abstraction: absBase,
        allLinks: [
          EntityLink(
            id: 'lnk-1',
            fromType: LinkEndpointType.chapter,
            fromId: 'ch-a',
            toType: LinkEndpointType.abstraction,
            toId: 'abs-1',
            relation: LinkRelation.example,
            createdAt: now,
          ),
          EntityLink(
            id: 'lnk-2',
            fromType: LinkEndpointType.chapter,
            fromId: 'ch-a',
            toType: LinkEndpointType.abstraction,
            toId: 'abs-1',
            relation: LinkRelation.boundary,
            createdAt: now,
          ),
        ],
        allChapters: [chSourceA],
        allCaptures: const [],
        allReflections: const [],
      );

      expect(result.maturity, AbstractionMaturity.draft);
      expect(result.distinctSourceCount, 1);
    });

    test('promotes to solid with 2 distinct sources, boundaries, example, and no jargon bias', () {
      final result = evaluator.evaluate(
        abstraction: absBase,
        allLinks: [
          EntityLink(
            id: 'lnk-1',
            fromType: LinkEndpointType.chapter,
            fromId: 'ch-a',
            toType: LinkEndpointType.abstraction,
            toId: 'abs-1',
            relation: LinkRelation.example,
            createdAt: now,
          ),
          EntityLink(
            id: 'lnk-2',
            fromType: LinkEndpointType.chapter,
            fromId: 'ch-b',
            toType: LinkEndpointType.abstraction,
            toId: 'abs-1',
            relation: LinkRelation.supports,
            createdAt: now,
          ),
        ],
        allChapters: [chSourceA, chSourceB],
        allCaptures: [
          Capture(
            id: 'cap-a',
            chapterId: 'ch-a',
            kind: CaptureKind.definition,
            text: 'MVCC — изоляция версий.',
            marginCue: 'версии',
            status: CaptureStatus.distilled,
            abstractionId: 'abs-1',
            createdAt: now,
          ),
        ],
        allReflections: [
          Reflection(
            id: 'refl-a',
            chapterId: 'ch-a',
            userText: 'MVCC даёт каждому свой снимок.',
            overlapRatio: 0.1,
            hasOwnExample: true,
            exampleNote: 'Ветка в git при чтении кода.',
            preservedConstraints: true,
            explainableWithoutJargon: true,
            createdAt: now,
          ),
        ],
      );

      expect(result.maturity, AbstractionMaturity.solid);
      expect(result.distinctSourceCount, 2);
      expect(result.hasJargonBias, isFalse);
    });

    test('multi-chapter: promotes to solid when one linked chapter supplies live own example even if another uses terms without example', () {
      final result = evaluator.evaluate(
        abstraction: absBase,
        allLinks: [
          EntityLink(
            id: 'lnk-1',
            fromType: LinkEndpointType.chapter,
            fromId: 'ch-a',
            toType: LinkEndpointType.abstraction,
            toId: 'abs-1',
            relation: LinkRelation.example,
            createdAt: now,
          ),
          EntityLink(
            id: 'lnk-2',
            fromType: LinkEndpointType.chapter,
            fromId: 'ch-b',
            toType: LinkEndpointType.abstraction,
            toId: 'abs-1',
            relation: LinkRelation.supports,
            createdAt: now,
          ),
        ],
        allChapters: [chSourceA, chSourceB],
        allCaptures: [
          Capture(
            id: 'cap-b',
            chapterId: 'ch-b',
            kind: CaptureKind.definition,
            text: 'MVCC — изоляция версий.',
            marginCue: 'версии',
            status: CaptureStatus.distilled,
            abstractionId: 'abs-1',
            createdAt: now,
          ),
        ],
        allReflections: [
          Reflection(
            id: 'refl-a',
            chapterId: 'ch-a',
            userText: 'Читатель работает со своим снимком состояния.',
            overlapRatio: 0.1,
            hasOwnExample: true,
            exampleNote: 'Ветка в git при ревью.',
            preservedConstraints: true,
            explainableWithoutJargon: true,
            createdAt: now,
          ),
          Reflection(
            id: 'refl-b',
            chapterId: 'ch-b',
            userText: 'Под капотом MVCC разделяет версии.',
            overlapRatio: 0.1,
            hasOwnExample: false,
            exampleNote: '',
            preservedConstraints: true,
            explainableWithoutJargon: false,
            createdAt: now,
          ),
        ],
      );

      expect(result.maturity, AbstractionMaturity.solid);
      expect(result.hasJargonBias, isFalse);
    });

    test('does not promote to solid with 2 sources when exampleNote is empty', () {
      final result = evaluator.evaluate(
        abstraction: absBase,
        allLinks: [
          EntityLink(
            id: 'lnk-1',
            fromType: LinkEndpointType.chapter,
            fromId: 'ch-a',
            toType: LinkEndpointType.abstraction,
            toId: 'abs-1',
            relation: LinkRelation.example,
            createdAt: now,
          ),
          EntityLink(
            id: 'lnk-2',
            fromType: LinkEndpointType.chapter,
            fromId: 'ch-b',
            toType: LinkEndpointType.abstraction,
            toId: 'abs-1',
            relation: LinkRelation.supports,
            createdAt: now,
          ),
        ],
        allChapters: [chSourceA, chSourceB],
        allCaptures: const [],
        allReflections: [
          Reflection(
            id: 'refl-a',
            chapterId: 'ch-a',
            userText: 'Вывод без живого примера.',
            overlapRatio: 0.1,
            hasOwnExample: true,
            exampleNote: '   ',
            preservedConstraints: true,
            explainableWithoutJargon: true,
            createdAt: now,
          ),
        ],
      );

      expect(result.maturity, AbstractionMaturity.draft);
    });
  });
}
