import 'package:anchor_read/domain/entities/capture.dart';
import 'package:anchor_read/domain/entities/entity_link.dart';
import 'package:anchor_read/domain/services/anchor_read_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const engine = AnchorReadEngine();
  final now = DateTime.utc(2026, 12, 23);

  group('AnchorReadEngine invariants', () {
    test('rejects chapter creation without pre_question', () {
      expect(
        () => engine.createChapterContract(
          id: 'ch-1',
          sourceId: 'src-1',
          sourceTitle: 'Книга',
          title: 'Глава 1',
          body: 'Текст',
          preQuestion: '   ',
          confidenceBefore: 3,
          now: now,
        ),
        throwsA(isA<DomainValidationException>()),
      );
    });

    test('rejects capture with empty or overly long marginCue (> 120 chars)', () {
      expect(
        () => engine.createCapture(
          id: 'cap-1',
          chapterId: 'ch-1',
          kind: CaptureKind.quote,
          text: 'Цитата',
          marginCue: '',
          now: now,
        ),
        throwsA(isA<DomainValidationException>()),
      );

      expect(
        () => engine.createCapture(
          id: 'cap-2',
          chapterId: 'ch-1',
          kind: CaptureKind.quote,
          text: 'Цитата',
          marginCue: 'а' * 121,
          now: now,
        ),
        throwsA(isA<DomainValidationException>()),
      );
    });

    test('rejects analogy link without anti_analogy', () {
      expect(
        () => engine.createLink(
          id: 'lnk-1',
          fromType: LinkEndpointType.chapter,
          fromId: 'ch-1',
          toType: LinkEndpointType.abstraction,
          toId: 'abs-1',
          relation: LinkRelation.analogy,
          antiAnalogy: '   ',
          now: now,
        ),
        throwsA(isA<DomainValidationException>()),
      );
    });
  });
}
