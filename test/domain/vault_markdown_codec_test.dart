import 'package:anchor_read/domain/entities/abstraction.dart';
import 'package:anchor_read/domain/entities/capture.dart';
import 'package:anchor_read/domain/entities/chapter.dart';
import 'package:anchor_read/domain/entities/entity_link.dart';
import 'package:anchor_read/domain/entities/reflection.dart';
import 'package:anchor_read/domain/entities/review_card.dart';
import 'package:anchor_read/domain/entities/source.dart';
import 'package:anchor_read/domain/markdown/slug_generator.dart';
import 'package:anchor_read/domain/markdown/vault_markdown_codec.dart';
import 'package:anchor_read/domain/markdown/yaml_frontmatter_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SlugGenerator & VaultMarkdownCodec', () {
    test('transliterates Cyrillic and appends id suffix for collision safety', () {
      final slugA = SlugGenerator.fileSlug('Изоляция транзакций', 'ch-001');
      final slugB = SlugGenerator.fileSlug('Изоляция транзакций', 'ch-002');
      expect(slugA, isNot(equals(slugB)));
      expect(slugA, contains('izolyatsiya-tranzaktsiy'));
      expect(slugA, endsWith('--ch-001'));
    });

    test('round-trips YAML frontmatter with Cyrillic, colons, quotes, hashes, and CRLF', () {
      final input = {
        'title': 'Глава 4: "Изоляция" — #1',
        'pre_question': 'Как "MVCC": работает\r\nв двух строках?',
        'tags': ['[[Конкурентный доступ]]', 'обычный: тег'],
        'count': 4,
      };
      final formatted = YamlFrontmatterCodec.format(input, 'Тело\r\nдокумента');
      final parsed = YamlFrontmatterCodec.parse(
        formatted.replaceAll('\n', '\r\n'),
      );

      expect(parsed.frontmatter['title'], 'Глава 4: "Изоляция" — #1');
      expect(
        parsed.frontmatter['pre_question'],
        'Как "MVCC": работает\nв двух строках?',
      );
      expect(
        YamlFrontmatterCodec.readStringList(parsed.frontmatter, 'tags'),
        ['[[Конкурентный доступ]]', 'обычный: тег'],
      );
      expect(YamlFrontmatterCodec.readNullableInt(parsed.frontmatter, 'count'), 4);
      expect(parsed.body.trim(), 'Тело\nдокумента');
    });

    test('round-trips chapter Markdown even when body contains Markdown headings', () {
      final now = DateTime.utc(2026, 12, 23, 12, 0);
      final chapter = Chapter(
        id: 'ch-001',
        sourceId: 'src-001',
        sourceTitle: 'Проектирование: "Системы"',
        title: 'Глава 4 — Изоляция',
        body: '## Вложенный заголовок в книге\nТекст с двоеточием: и "кавычками".\n\n## Зацепки\nЛожный заголовок внутри исходника.',
        status: ChapterStatus.distilled,
        preQuestion: 'Как обеспечить чтение без глобального лока?',
        preGuess: 'Версионирование строк',
        confidenceBefore: 4,
        surpriseLevel: SurpriseLevel.surprised,
        createdAt: now,
        updatedAt: now,
      );

      final captures = [
        Capture(
          id: 'cap-001',
          chapterId: 'ch-001',
          kind: CaptureKind.definition,
          text: 'MVCC: читатели видят снимок\nи не ждут писателей.',
          marginCue: 'снимки | без блокировок: важно',
          status: CaptureStatus.distilled,
          abstractionId: 'abs-001',
          createdAt: now,
        ),
      ];

      final links = [
        EntityLink(
          id: 'lnk-001',
          fromType: LinkEndpointType.capture,
          fromId: 'cap-001',
          toType: LinkEndpointType.abstraction,
          toId: 'abs-001',
          relation: LinkRelation.analogy,
          whyNote: 'Похоже на ветки git',
          antiAnalogy: 'В БД старые версии очищаются сборщиком, а git хранит историю вечно.',
          createdAt: now,
        ),
      ];

      final reflection = Reflection(
        id: 'refl-001',
        chapterId: 'ch-001',
        userText: 'Свой вывод с переносом:\nстрока два.',
        overlapRatio: 0.12,
        hasOwnExample: true,
        exampleNote: 'Ветка отчёта "за вчера"',
        preservedConstraints: true,
        boundaryNote: 'Конфликт записи одной строки требует отката.',
        explainableWithoutJargon: true,
        openQuestion: 'Как работает vacuum под нагрузкой?',
        createdAt: now,
      );

      final reviewCard = ReviewCard(
        id: 'rev-ch-001',
        targetType: ReviewTargetType.chapter,
        targetId: 'ch-001',
        promptType: ReviewPromptType.chapterQuestion,
        nextDueAt: DateTime.utc(2026, 12, 26),
        intervalDays: 3,
        easeFactor: 2.5,
        repetitions: 1,
      );

      final encoded = VaultMarkdownCodec.encodeChapter(
        chapter: chapter,
        captures: captures,
        outgoingLinks: links,
        abstractionTitlesById: const {
          'abs-001': 'Конкурентный доступ',
        },
        reflection: reflection,
        reviewCard: reviewCard,
      );

      expect(encoded, contains('[[Конкурентный доступ]]'));

      final parsed = VaultMarkdownCodec.parseChapter(encoded);
      expect(parsed.chapter.id, chapter.id);
      expect(parsed.chapter.body, chapter.body);
      expect(parsed.chapter.preQuestion, chapter.preQuestion);
      expect(parsed.chapter.surpriseLevel, SurpriseLevel.surprised);
      expect(parsed.captures.length, 1);
      expect(parsed.captures.first.marginCue, 'снимки | без блокировок: важно');
      expect(parsed.captures.first.text, captures.first.text);
      expect(parsed.outgoingLinks.length, 1);
      expect(parsed.outgoingLinks.first.antiAnalogy, links.first.antiAnalogy);
      expect(parsed.reflection?.hasOwnExample, isTrue);
      expect(parsed.reflection?.openQuestion, reflection.openQuestion);
      expect(parsed.reviewCard?.intervalDays, 3);
      expect(parsed.reviewCard?.nextDueAt.isUtc, isTrue);
      expect(parsed.reviewCard?.nextDueAt, DateTime.utc(2026, 12, 26));
    });

    test('preserves subheadings and literal body markers inside reflection and abstraction blocks', () {
      final now = DateTime.utc(2026, 12, 23);
      final chapter = Chapter(
        id: 'ch-sub',
        sourceId: 'src-1',
        sourceTitle: 'Книга',
        title: 'Глава с разметкой',
        body: 'Истинный текст главы.',
        status: ChapterStatus.distilled,
        preQuestion: 'Вопрос?',
        confidenceBefore: 4,
        createdAt: now,
        updatedAt: now,
      );
      final capture = Capture(
        id: 'cap-marker',
        chapterId: 'ch-sub',
        kind: CaptureKind.quote,
        text: 'Цитата с маркером:\n${VaultMarkdownCodec.bodyStartMarker}\nКонец цитаты.',
        marginCue: 'маркер в тексте',
        status: CaptureStatus.distilled,
        createdAt: now,
      );
      final reflection = Reflection(
        id: 'refl-sub',
        chapterId: 'ch-sub',
        userText:
            '## Пример\nСвой подзаголовок\n## Чек-лист самопроверки\nЛожный блок и ${VaultMarkdownCodec.bodyStartMarker}',
        overlapRatio: 0.1,
        hasOwnExample: true,
        exampleNote: 'Живой пример',
        preservedConstraints: true,
        boundaryNote: 'Граница',
        explainableWithoutJargon: true,
        openQuestion: 'Открытый вопрос?',
        createdAt: now,
      );

      final encoded = VaultMarkdownCodec.encodeChapter(
        chapter: chapter,
        captures: [capture],
        outgoingLinks: const [],
        abstractionTitlesById: const {},
        reflection: reflection,
      );
      final parsed = VaultMarkdownCodec.parseChapter(encoded);

      expect(parsed.captures.single.text, capture.text);
      expect(parsed.reflection?.userText, reflection.userText);
      expect(parsed.reflection?.exampleNote, 'Живой пример');
      expect(parsed.chapter.body, chapter.body);

      // Orphaned section end marker fallback (manually edited in Obsidian).
      final withoutEnd = encoded.replaceAll(
        '${VaultMarkdownCodec.reflectionEndMarker}\n',
        '',
      );
      final recovered = VaultMarkdownCodec.parseChapter(withoutEnd);
      expect(recovered.reflection?.userText, contains('## Пример'));
      expect(recovered.reflection?.exampleNote, 'Живой пример');

      // Abstraction subheadings inside plainSummary and boundaries.
      final abs = Abstraction(
        id: 'abs-sub',
        title: 'Абстракция с подзаголовками',
        plainSummary: '## Пример\nВнутри сути',
        boundaries: '## Границы\nВнутри границ',
        maturity: AbstractionMaturity.draft,
        createdAt: now,
        updatedAt: now,
      );
      final absParsed = VaultMarkdownCodec.parseAbstraction(
        VaultMarkdownCodec.encodeAbstraction(
          abstraction: abs,
          outgoingLinks: const [],
          targetTitlesById: const {},
        ),
      );
      expect(absParsed.abstraction.plainSummary, abs.plainSummary);
      expect(absParsed.abstraction.boundaries, abs.boundaries);
    });

    test('round-trips chapter.body for empty and newline variants', () {
      final now = DateTime.utc(2026, 12, 23);
      for (final variant in ['', 'abc', 'abc\n', 'abc\n\n']) {
        final chapter = Chapter(
          id: 'ch-nl',
          sourceId: 'src-1',
          sourceTitle: 'Книга',
          title: 'Глава',
          body: variant,
          status: ChapterStatus.reading,
          preQuestion: 'Вопрос?',
          confidenceBefore: 3,
          createdAt: now,
          updatedAt: now,
        );
        final encoded = VaultMarkdownCodec.encodeChapter(
          chapter: chapter,
          captures: const [],
          outgoingLinks: const [],
          abstractionTitlesById: const {},
        );
        final parsed = VaultMarkdownCodec.parseChapter(encoded);
        expect(parsed.chapter.body, variant);
      }
    });

    test('warns on invalid dates and skips analogy links missing anti_analogy; rejects missing id', () {
      const brokenChapter = '''---
id: "ch-warn"
source_id: "src-1"
source_title: "Книга"
chapter_title: "Глава с предупреждениями"
status: "distilled"
pre_question: "Зачем?"
confidence_before: 3
created_at: "2026-12-01T10:00:00Z"
updated_at: "2026-12-01T10:00:00Z"
next_review: "2026-02-31"
links:
  - id: "lnk-bad"
    from_type: "chapter"
    from_id: "ch-warn"
    to_type: "abstraction"
    to_id: "abs-1"
    relation: "analogy"
    created_at: "2026-12-01T10:00:00Z"
  - id: "lnk-ok"
    from_type: "chapter"
    from_id: "ch-warn"
    to_type: "abstraction"
    to_id: "abs-1"
    relation: "supports"
    created_at: "2026-12-01T10:00:00Z"
---

## Зацепки
- [quote] id=cap-legacy | cue="старый формат" | status=inbox
  > Сохраняем обратную совместимость   

## Текст главы
<!-- anchorread:body:start -->
Текст
''';

      final parsed = VaultMarkdownCodec.parseChapter(brokenChapter);
      expect(parsed.warnings.length, 2);
      expect(parsed.warnings.any((w) => w.contains('next_review')), isTrue);
      expect(parsed.warnings.any((w) => w.contains('anti_analogy')), isTrue);
      expect(parsed.outgoingLinks.map((l) => l.id), ['lnk-ok']);
      expect(parsed.captures.single.id, 'cap-legacy');
      expect(parsed.captures.single.text, 'Сохраняем обратную совместимость   ');

      const missingIdDoc = '''---
title: "Посторонний файл без id"
---
Просто заметка Obsidian.
''';
      expect(
        () => VaultMarkdownCodec.parseSource(missingIdDoc),
        throwsFormatException,
      );
      expect(
        () => VaultMarkdownCodec.parseChapter(missingIdDoc),
        throwsFormatException,
      );
      expect(
        () => VaultMarkdownCodec.parseAbstraction(missingIdDoc),
        throwsFormatException,
      );
    });

    test('round-trips abstraction Markdown with WikiLinks and review card', () {
      final now = DateTime.utc(2026, 12, 23);
      final abstraction = Abstraction(
        id: 'abs-001',
        title: 'Конкурентный доступ',
        plainSummary: 'Разделение чтения и записи через версии.',
        boundaries: 'Не решает конфликт одновременного изменения одной ячейки.',
        maturity: AbstractionMaturity.draft,
        createdAt: now,
        updatedAt: now,
      );
      final encoded = VaultMarkdownCodec.encodeAbstraction(
        abstraction: abstraction,
        outgoingLinks: [
          EntityLink(
            id: 'lnk-abs-1',
            fromType: LinkEndpointType.abstraction,
            fromId: 'abs-001',
            toType: LinkEndpointType.abstraction,
            toId: 'abs-002',
            relation: LinkRelation.analogy,
            whyNote: 'Снимок как коммит',
            antiAnalogy: 'В БД снимки короткоживущие.',
            createdAt: now,
          ),
        ],
        targetTitlesById: const {'abs-002': 'Неизменяемые структуры'},
        reviewCard: ReviewCard(
          id: 'rev-abs-001',
          targetType: ReviewTargetType.abstraction,
          targetId: 'abs-001',
          promptType: ReviewPromptType.abstractionExplain,
          nextDueAt: DateTime(2026, 12, 25),
          intervalDays: 2,
          easeFactor: 2.35,
          repetitions: 1,
        ),
      );

      expect(encoded, contains('[[Неизменяемые структуры]]'));
      final parsed = VaultMarkdownCodec.parseAbstraction(encoded);
      expect(parsed.abstraction.title, abstraction.title);
      expect(parsed.abstraction.plainSummary, abstraction.plainSummary);
      expect(parsed.abstraction.boundaries, abstraction.boundaries);
      expect(parsed.outgoingLinks.single.antiAnalogy, 'В БД снимки короткоживущие.');
      expect(parsed.reviewCard?.intervalDays, 2);
    });

    test('loads legacy markdown without PDF fields and round-trips new PDF fields + WikiLinks', () {
      const legacySourceMd = '''---
id: "src-legacy"
title: "Старая книга"
created_at: "2026-12-01T10:00:00Z"
---

Краткое описание источника.
''';
      final parsedLegacySource = VaultMarkdownCodec.parseSource(legacySourceMd);
      expect(parsedLegacySource.source.hasPdf, isFalse);
      expect(parsedLegacySource.source.pdfPageOffset, 0);

      final now = DateTime.utc(2026, 12, 24, 9);
      final pdfSource = Source(
        id: 'src-pdf-1',
        title: 'Designing Data-Intensive Applications',
        author: 'Martin Kleppmann',
        createdAt: now,
        pdfStorage: PdfStorageMode.managed,
        pdfPath: 'assets/pdf/designing-data-intensive-applications--src-pdf-1.pdf',
        pdfSha256: 'abc123sha',
        pdfPageCount: 616,
        pdfPageOffset: 14,
      );
      final sourceEncoded = VaultMarkdownCodec.encodeSource(source: pdfSource);
      final sourceDecoded = VaultMarkdownCodec.parseSource(sourceEncoded);
      expect(sourceDecoded.source.pdfStorage, PdfStorageMode.managed);
      expect(sourceDecoded.source.pdfPath, pdfSource.pdfPath);
      expect(sourceDecoded.source.pdfSha256, 'abc123sha');
      expect(sourceDecoded.source.pdfPageCount, 616);
      expect(sourceDecoded.source.pdfPageOffset, 14);

      final pdfChapter = Chapter(
        id: 'ch-pdf-1',
        sourceId: pdfSource.id,
        sourceTitle: pdfSource.title,
        title: 'Глава 7 — Транзакции',
        body: '',
        status: ChapterStatus.reading,
        preQuestion: 'Как работает изоляция снимков?',
        confidenceBefore: 4,
        createdAt: now,
        updatedAt: now,
        contentMode: ChapterContentMode.pdfRange,
        pageStart: 221,
        pageEnd: 268,
      );

      // Include [[...]] simultaneously inside cue= / ref= AND trailing Obsidian PDF link.
      final pdfCapture = Capture(
        id: 'cap-pdf-1',
        chapterId: pdfChapter.id,
        kind: CaptureKind.definition,
        text: 'Snapshot isolation keeps readers from blocking writers.',
        marginCue: 'связь [[MVCC]] без лока',
        status: CaptureStatus.distilled,
        abstractionId: 'abs-mvcc',
        createdAt: now,
        pageNumber: 237,
        printedPage: 223,
      );
      final captureLink = EntityLink(
        id: 'lnk-pdf-cap',
        fromType: LinkEndpointType.capture,
        fromId: pdfCapture.id,
        toType: LinkEndpointType.abstraction,
        toId: 'abs-mvcc',
        relation: LinkRelation.example,
        createdAt: now,
      );

      final chapterEncoded = VaultMarkdownCodec.encodeChapter(
        chapter: pdfChapter,
        captures: [pdfCapture],
        outgoingLinks: [captureLink],
        abstractionTitlesById: const {'abs-mvcc': 'MVCC [[Снимки]]'},
        source: pdfSource,
      );

      expect(
        chapterEncoded,
        contains(
          '[[assets/pdf/designing-data-intensive-applications--src-pdf-1.pdf#page=237|стр. 223]]',
        ),
      );

      final chapterDecoded = VaultMarkdownCodec.parseChapter(chapterEncoded);
      expect(chapterDecoded.chapter.contentMode, ChapterContentMode.pdfRange);
      expect(chapterDecoded.chapter.pageStart, 221);
      expect(chapterDecoded.chapter.pageEnd, 268);
      final restoredCap = chapterDecoded.captures.single;
      expect(restoredCap.marginCue, 'связь [[MVCC]] без лока');
      expect(restoredCap.pageNumber, 237);
      expect(restoredCap.printedPage, 223);
      expect(restoredCap.abstractionId, 'abs-mvcc');
    });
  });
}
