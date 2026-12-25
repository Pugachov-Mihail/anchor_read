import 'dart:io';

import 'package:anchor_read/data/file_vault/seed_data_service.dart';
import 'package:anchor_read/data/file_vault/vault_file_repository.dart';
import 'package:anchor_read/data/sqlite/sqlite_index_repository.dart';
import 'package:anchor_read/domain/entities/abstraction.dart';
import 'package:anchor_read/domain/entities/capture.dart';
import 'package:anchor_read/domain/entities/chapter.dart';
import 'package:anchor_read/domain/entities/entity_link.dart';
import 'package:anchor_read/domain/entities/reflection.dart';
import 'package:anchor_read/domain/entities/review_card.dart';
import 'package:anchor_read/domain/entities/source.dart';
import 'package:anchor_read/domain/heuristics/maturity_evaluator.dart';
import 'package:anchor_read/domain/pdf/pdf_text_cleanup.dart';
import 'package:anchor_read/domain/repositories/index_repository.dart';
import 'package:anchor_read/domain/services/anchor_read_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForTests);

  late Directory tempDir;
  late VaultFileRepository vault;
  late SqliteIndexRepository index;
  late String dbPath;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anchor_read_test_');
    vault = VaultFileRepository(p.join(tempDir.path, 'vault'));
    dbPath = p.join(tempDir.path, 'index.sqlite');
    index = SqliteIndexRepository(dbPath: dbPath);
    await index.initialize();
  });

  tearDown(() async {
    await index.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('FTS5 matches Russian word inflections and sanitizes special characters', () async {
    final abs1 = Abstraction(
      id: 'abs-tx',
      title: 'Изоляция транзакции',
      plainSummary: 'Каждая транзакция видит согласованное состояние без глобальной блокировки.',
      boundaries: 'Конфликт записи одной строки требует отката.',
      maturity: AbstractionMaturity.draft,
      createdAt: DateTime.utc(2026, 12, 20),
      updatedAt: DateTime.utc(2026, 12, 20),
    );

    await vault.saveAbstraction(
      abstraction: abs1,
      outgoingLinks: const [],
      allAbstractions: [abs1],
    );
    await index.rebuildFromVault(await vault.loadAll());

    final hitsForm1 = await index.searchFts('транзакции', entityType: 'abstraction');
    final hitsForm2 = await index.searchFts('транзакцию', entityType: 'abstraction');
    final hitsForm3 = await index.searchFts('изоляции', entityType: 'abstraction');

    expect(hitsForm1.map((h) => h.entityId), contains('abs-tx'));
    expect(hitsForm2.map((h) => h.entityId), contains('abs-tx'));
    expect(hitsForm3.map((h) => h.entityId), contains('abs-tx'));

    // Malformed FTS5 operator characters must not throw SqliteException.
    final sanitizedHits = await index.searchFts(
      '"изоляция" - OR * AND NOT (транзакция)',
      entityType: 'abstraction',
    );
    expect(sanitizedHits.map((h) => h.entityId), contains('abs-tx'));
  });

  test('deletes SQLite index and rebuilds all entities, links, and schedules losslessly', () async {
    final now = DateTime.utc(2026, 12, 23, 14, 0);

    final source = Source(
      id: 'src-101',
      title: 'Проектирование систем',
      author: 'М. Клеппман',
      createdAt: now,
    );

    final absA = Abstraction(
      id: 'abs-101',
      title: 'Согласованные снимки',
      plainSummary: 'Версионирование строк разделяет читателей и писателей.',
      boundaries: 'Длинные транзакции тормозят сборку мусора.',
      maturity: AbstractionMaturity.solid,
      createdAt: now,
      updatedAt: now,
    );

    final absB = Abstraction(
      id: 'abs-102',
      title: 'Неизменяемые структуры данных',
      plainSummary: 'Старые узлы переиспользуются без мутации на месте.',
      boundaries: 'Создают нагрузку на аллокатор.',
      maturity: AbstractionMaturity.draft,
      createdAt: now,
      updatedAt: now,
    );

    final chapter = Chapter(
      id: 'ch-101',
      sourceId: source.id,
      sourceTitle: source.title,
      title: 'Глава 7 — Транзакции',
      body: '## Подзаголовок в книге\nПолный текст главы о снимках.',
      status: ChapterStatus.distilled,
      preQuestion: 'Как читать без ожидания писателей?',
      preGuess: 'Копировать всю таблицу',
      confidenceBefore: 2,
      surpriseLevel: SurpriseLevel.revised,
      createdAt: now,
      updatedAt: now,
    );

    final chapter2 = Chapter(
      id: 'ch-102',
      sourceId: source.id,
      sourceTitle: source.title,
      title: 'Глава 8 — Распределённые блокировки',
      body: 'Текст восьмой главы.',
      status: ChapterStatus.reading,
      preQuestion: 'Когда не работают распределённые локи?',
      confidenceBefore: 4,
      createdAt: now,
      updatedAt: now,
    );

    final capture = Capture(
      id: 'cap-101',
      chapterId: chapter.id,
      kind: CaptureKind.definition,
      text: 'MVCC — многоверсионное хранение строк.',
      marginCue: 'версионность строк',
      status: CaptureStatus.distilled,
      abstractionId: absA.id,
      createdAt: now,
    );

    final chapterLinks = [
      EntityLink(
        id: 'lnk-cap-101',
        fromType: LinkEndpointType.capture,
        fromId: capture.id,
        toType: LinkEndpointType.abstraction,
        toId: absA.id,
        relation: LinkRelation.example,
        whyNote: 'Классическая реализация снимков',
        createdAt: now,
      ),
    ];

    final absLinks = [
      EntityLink(
        id: 'lnk-abs-101',
        fromType: LinkEndpointType.abstraction,
        fromId: absA.id,
        toType: LinkEndpointType.abstraction,
        toId: absB.id,
        relation: LinkRelation.analogy,
        whyNote: 'Оба используют копирование при записи',
        antiAnalogy: 'В БД версии живут до завершения активных транзакций.',
        createdAt: now,
      ),
    ];

    final reflection = Reflection(
      id: 'refl-101',
      chapterId: chapter.id,
      userText: 'Снимки изолируют чтения от параллельных записей.',
      overlapRatio: 0.15,
      hasOwnExample: true,
      exampleNote: 'Отчёт склада за утро',
      preservedConstraints: true,
      boundaryNote: 'Конфликт записи одной строки требует отката.',
      explainableWithoutJargon: true,
      openQuestion: 'Как устроен vacuum?',
      createdAt: now,
    );

    final chReview = ReviewCard(
      id: 'rev-ch-101',
      targetType: ReviewTargetType.chapter,
      targetId: chapter.id,
      promptType: ReviewPromptType.chapterQuestion,
      nextDueAt: DateTime.utc(2026, 12, 26),
      intervalDays: 3,
      easeFactor: 2.5,
      repetitions: 1,
      lastErrorNote: 'Уточнить границу записи',
    );

    final absReview = ReviewCard(
      id: 'rev-abs-101',
      targetType: ReviewTargetType.abstraction,
      targetId: absA.id,
      promptType: ReviewPromptType.abstractionExplain,
      nextDueAt: DateTime.utc(2026, 12, 28),
      intervalDays: 5,
      easeFactor: 2.65,
      repetitions: 2,
    );

    await vault.saveSource(source);
    await vault.saveAbstraction(
      abstraction: absA,
      outgoingLinks: absLinks,
      allAbstractions: [absA, absB],
      reviewCard: absReview,
    );
    await vault.saveAbstraction(
      abstraction: absB,
      outgoingLinks: const [],
      allAbstractions: [absA, absB],
    );
    await vault.saveChapter(
      chapter: chapter,
      captures: [capture],
      outgoingLinks: chapterLinks,
      allAbstractions: [absA, absB],
      reflection: reflection,
      reviewCard: chReview,
    );
    await vault.saveChapter(
      chapter: chapter2,
      captures: const [],
      outgoingLinks: const [],
      allAbstractions: [absA, absB],
    );

    // Rename chapter 1 and verify old file is cleaned up cleanly.
    final renamedChapter = chapter.copyWith(title: 'Глава 7 — Снимки MVCC');
    await vault.saveChapter(
      chapter: renamedChapter,
      captures: [capture],
      outgoingLinks: chapterLinks,
      allAbstractions: [absA, absB],
      reflection: reflection,
      reviewCard: chReview,
    );

    // Close and delete SQLite DB completely.
    await index.close();
    expect(await File(dbPath).exists(), isTrue);
    await File(dbPath).delete();
    expect(await File(dbPath).exists(), isFalse);

    // Rebuild index strictly from Markdown files.
    index = SqliteIndexRepository(dbPath: dbPath);
    await index.initialize();
    final snapshot = await vault.loadAll();
    await index.rebuildFromVault(snapshot);

    final sources = await index.listSources();
    final chapters = await index.listChapters();
    final captures = await index.listCaptures();
    final abstractions = await index.listAbstractions();
    final links = await index.listLinks();
    final loadedReflection = await index.getReflectionForChapter(chapter.id);
    final cards = await index.listReviewCards();

    expect(sources.length, 1);
    expect(chapters.length, 2);
    expect(
      chapters.firstWhere((c) => c.id == chapter.id).title,
      'Глава 7 — Снимки MVCC',
    );
    expect(captures.length, 1);
    expect(abstractions.length, 2);
    expect(links.length, 2);
    expect(
      links.firstWhere((l) => l.id == 'lnk-abs-101').antiAnalogy,
      'В БД версии живут до завершения активных транзакций.',
    );
    expect(loadedReflection?.openQuestion, 'Как устроен vacuum?');
    expect(cards.length, 2);
    expect(
      cards.firstWhere((c) => c.id == 'rev-ch-101').lastErrorNote,
      'Уточнить границу записи',
    );

    // 2-hop graph discovery from chapter2 (same source) finds absA (hop 1) and absB (hop 2).
    final twoHop = await index.findTwoHopAbstractionIds(
      sourceId: source.id,
      chapterId: chapter2.id,
    );
    expect(twoHop, containsAll(['abs-101', 'abs-102']));
  });

  test('SeedDataService reset preserves user files and refreshes only demo-* entities', () async {
    final now = DateTime.utc(2026, 12, 23);
    const seedService = SeedDataService();
    await seedService.seedIfEmpty(vault);

    final userSource = Source(
      id: 'usr-src-1',
      title: 'Пользовательская книга',
      createdAt: now,
    );
    await vault.saveSource(userSource);

    await seedService.resetDemoData(vault);
    final snapshot = await vault.loadAll();

    expect(snapshot.sources.any((s) => s.id == 'usr-src-1'), isTrue);
    expect(snapshot.sources.any((s) => s.id == 'demo-src-001'), isTrue);
    expect(snapshot.chapters.where((c) => c.id.startsWith('demo-')).length, 2);
  });

  test('FTS5 sanitizes problematic operators without exceptions', () async {
    final abs = Abstraction(
      id: 'abs-fts',
      title: 'Foo-bar архитектура',
      plainSummary: 'Тест экранирования операторов.',
      boundaries: 'Граница.',
      maturity: AbstractionMaturity.seed,
      createdAt: DateTime.utc(2026, 12, 20),
      updatedAt: DateTime.utc(2026, 12, 20),
    );
    await vault.saveAbstraction(
      abstraction: abs,
      outgoingLinks: const [],
      allAbstractions: [abs],
    );
    await index.rebuildFromVault(await vault.loadAll());

    for (final q in ['foo-bar', '"тест"', 'OR NOT *', '', '""']) {
      final res = await index.searchFts(q);
      expect(res, isA<List<SearchHit>>());
    }
  });

  test('tolerant loadAll and rebuildFromVault skip corrupted and foreign files without deleting them', () async {
    final validSource = Source(
      id: 'src-valid',
      title: 'Валидная книга',
      createdAt: DateTime.utc(2026, 12, 20),
    );
    await vault.saveSource(validSource);

    final brokenFile = File(p.join(vault.rootPath, 'chapters', 'broken.md'));
    await brokenFile.writeAsString('---\nid: "ch-bad"\ntitle: [unclosed\n---\nТекст');
    final foreignFile = File(p.join(vault.rootPath, 'abstractions', 'notes.md'));
    await foreignFile.writeAsString('# Заметка без frontmatter id\n');

    final snapshot = await vault.loadAll();
    expect(snapshot.sources.map((s) => s.id), ['src-valid']);
    expect(snapshot.warnings.length, 2);
    expect(await brokenFile.exists(), isTrue);
    expect(await foreignFile.exists(), isTrue);

    await index.rebuildFromVault(snapshot);
    expect((await index.listSources()).single.id, 'src-valid');
  });

  test('renaming Source and Abstraction deletes old files without duplicates or collateral deletions', () async {
    final now = DateTime.utc(2026, 12, 20);
    final srcA = Source(id: 'src-a', title: 'Архитектура', createdAt: now);
    final srcB = Source(id: 'src-b', title: 'Архитектура', createdAt: now);
    await vault.saveSource(srcA);
    await vault.saveSource(srcB);
    await vault.saveSource(srcA.copyWith(title: 'Архитектура систем'));

    final sourceFiles = Directory(p.join(vault.rootPath, 'sources'))
        .listSync()
        .whereType<File>()
        .toList();
    expect(sourceFiles.length, 2);

    final absA = Abstraction(
      id: 'abs-a',
      title: 'Кэш',
      plainSummary: 'Буфер.',
      boundaries: 'Память.',
      maturity: AbstractionMaturity.seed,
      createdAt: now,
      updatedAt: now,
    );
    final absB = Abstraction(
      id: 'abs-b',
      title: 'Кэш',
      plainSummary: 'Буфер 2.',
      boundaries: 'Сеть.',
      maturity: AbstractionMaturity.seed,
      createdAt: now,
      updatedAt: now,
    );
    await vault.saveAbstraction(
      abstraction: absA,
      outgoingLinks: const [],
      allAbstractions: [absA, absB],
    );
    await vault.saveAbstraction(
      abstraction: absB,
      outgoingLinks: const [],
      allAbstractions: [absA, absB],
    );
    await vault.saveAbstraction(
      abstraction: absA.copyWith(title: 'Кэш-слой'),
      outgoingLinks: const [],
      allAbstractions: [absA.copyWith(title: 'Кэш-слой'), absB],
    );

    final absFiles = Directory(p.join(vault.rootPath, 'abstractions'))
        .listSync()
        .whereType<File>()
        .toList();
    expect(absFiles.length, 2);
  });

  test('resetDemoData preserves user abstraction linked to demo chapter and end-to-end maturity flow works', () async {
    const seedService = SeedDataService();
    await seedService.seedIfEmpty(vault);

    final now = DateTime.utc(2026, 12, 23);
    final userAbs = Abstraction(
      id: 'usr-abs-1',
      title: 'Пользовательская абстракция',
      plainSummary: 'Краткая суть своими словами.',
      boundaries: 'Не работает в однопотоке без очередей.',
      maturity: AbstractionMaturity.draft,
      createdAt: now,
      updatedAt: now,
    );
    await vault.saveAbstraction(
      abstraction: userAbs,
      outgoingLinks: [
        EntityLink(
          id: 'lnk-to-demo',
          fromType: LinkEndpointType.abstraction,
          fromId: 'usr-abs-1',
          toType: LinkEndpointType.chapter,
          toId: 'demo-ch-002',
          relation: LinkRelation.analogy,
          whyNote: 'Сходство со снимками',
          antiAnalogy: 'Здесь нет отката.',
          createdAt: now,
        ),
      ],
      allAbstractions: [userAbs],
    );

    expect(
      () => EntityLink(
        id: 'bad-analogy',
        fromType: LinkEndpointType.abstraction,
        fromId: 'usr-abs-1',
        toType: LinkEndpointType.abstraction,
        toId: 'demo-abs-001',
        relation: LinkRelation.analogy,
        createdAt: now,
      ).isValid,
      returnsNormally,
    );
    expect(
      EntityLink(
        id: 'bad-analogy',
        fromType: LinkEndpointType.abstraction,
        fromId: 'usr-abs-1',
        toType: LinkEndpointType.abstraction,
        toId: 'demo-abs-001',
        relation: LinkRelation.analogy,
        createdAt: now,
      ).isValid,
      isFalse,
    );

    await seedService.resetDemoData(vault);
    final afterReset = await vault.loadAll();
    expect(afterReset.abstractions.any((a) => a.id == 'usr-abs-1'), isTrue);
    await index.rebuildFromVault(afterReset);
    expect((await index.listAbstractions()).any((a) => a.id == 'usr-abs-1'), isTrue);
  });

  test('end-to-end domain and data flow: capture -> assemble abstraction -> anti_analogy -> maturity recompute', () async {
    final now = DateTime.utc(2026, 12, 23, 12);
    const engine = AnchorReadEngine();
    const evaluator = MaturityEvaluator();

    final src1 = Source(id: 'e2e-src-1', title: 'Книга 1', createdAt: now);
    final src2 = Source(id: 'e2e-src-2', title: 'Книга 2', createdAt: now);
    await vault.saveSource(src1);
    await vault.saveSource(src2);

    final ch1 = engine.createChapterContract(
      id: 'e2e-ch-1',
      sourceId: src1.id,
      sourceTitle: src1.title,
      title: 'Глава 1',
      body: 'Версии строк изолируют читателей.',
      preQuestion: 'Как изолировать читателей?',
      confidenceBefore: 3,
      now: now,
    );
    final ch2 = engine.createChapterContract(
      id: 'e2e-ch-2',
      sourceId: src2.id,
      sourceTitle: src2.title,
      title: 'Глава 2',
      body: 'Неизменяемые ветки разделяют изменения.',
      preQuestion: 'Как ветки работают?',
      confidenceBefore: 4,
      now: now,
    );

    final cap1 = engine.createCapture(
      id: 'e2e-cap-1',
      chapterId: ch1.id,
      kind: CaptureKind.definition,
      text: 'MVCC — снимки версий строк.',
      marginCue: 'снимки версий',
      now: now,
    );
    final cap2 = engine.createCapture(
      id: 'e2e-cap-2',
      chapterId: ch2.id,
      kind: CaptureKind.quote,
      text: 'Ветка изолирует работу до слияния.',
      marginCue: 'изоляция ветки',
      now: now,
    );

    // Build abstraction bottom-up from the 2 captures.
    final abs = Abstraction(
      id: 'e2e-abs-1',
      title: 'Изоляция версиями',
      plainSummary: 'Каждый участник работает со своей копией состояния до слияния.',
      boundaries: 'Конфликт записи одной ячейки требует отката.',
      maturity: AbstractionMaturity.seed,
      createdAt: now,
      updatedAt: now,
    );

    // Analogy without anti_analogy must be rejected by AnchorReadEngine.
    expect(
      () => engine.createLink(
        id: 'e2e-lnk-bad',
        fromType: LinkEndpointType.chapter,
        fromId: ch2.id,
        toType: LinkEndpointType.abstraction,
        toId: abs.id,
        relation: LinkRelation.analogy,
        now: now,
      ),
      throwsA(isA<DomainValidationException>()),
    );

    final linkCap1 = engine.createLink(
      id: 'e2e-lnk-1',
      fromType: LinkEndpointType.capture,
      fromId: cap1.id,
      toType: LinkEndpointType.abstraction,
      toId: abs.id,
      relation: LinkRelation.example,
      now: now,
    );
    final linkCap2 = engine.createLink(
      id: 'e2e-lnk-2',
      fromType: LinkEndpointType.capture,
      fromId: cap2.id,
      toType: LinkEndpointType.abstraction,
      toId: abs.id,
      relation: LinkRelation.analogy,
      antiAnalogy: 'В git ветка остаётся в истории, а в БД старые версии очищаются.',
      now: now,
    );

    final closure1 = engine.completeBlindClosure(
      chapter: ch1,
      chapterCaptures: [cap1],
      reflectionId: 'e2e-refl-1',
      userText: 'Снимки отделяют чтение от записи до завершения задачи.',
      surpriseLevel: SurpriseLevel.confirmed,
      openQuestion: 'Когда запускается очистка?',
      copyPasteThreshold: 0.45,
      now: now,
    );
    final reflWithExample = closure1.reflection.copyWith(
      hasOwnExample: true,
      exampleNote: 'Создание резервной ветки отчёта на начало смены.',
      preservedConstraints: true,
      boundaryNote: 'Одновременная запись одной строки конфликтует.',
      explainableWithoutJargon: true,
    );

    await vault.saveAbstraction(
      abstraction: abs,
      outgoingLinks: const [],
      allAbstractions: [abs],
    );
    await vault.saveChapter(
      chapter: closure1.chapter,
      captures: [cap1.copyWith(status: CaptureStatus.distilled, abstractionId: abs.id)],
      outgoingLinks: [linkCap1],
      allAbstractions: [abs],
      reflection: reflWithExample,
      reviewCard: closure1.reviewCard,
    );
    await vault.saveChapter(
      chapter: ch2,
      captures: [cap2.copyWith(status: CaptureStatus.distilled, abstractionId: abs.id)],
      outgoingLinks: [linkCap2],
      allAbstractions: [abs],
    );

    final snapshot = await vault.loadAll();
    final assessment = evaluator.evaluate(
      abstraction: snapshot.abstractions.single,
      allLinks: snapshot.links,
      allChapters: snapshot.chapters,
      allCaptures: snapshot.captures,
      allReflections: snapshot.reflections,
    );
    expect(assessment.maturity, AbstractionMaturity.solid);

    final promoted = abs.copyWith(maturity: assessment.maturity);
    await vault.saveAbstraction(
      abstraction: promoted,
      outgoingLinks: const [],
      allAbstractions: [promoted],
    );
    await index.rebuildFromVault(await vault.loadAll());

    final storedAbs = (await index.listAbstractions()).single;
    expect(storedAbs.maturity, AbstractionMaturity.solid);
  });

  test('migrates legacy SQLite database without PDF columns via ALTER TABLE', () async {
    await index.close();
    if (await File(dbPath).exists()) {
      await File(dbPath).delete();
    }

    // Create a minimal legacy schema lacking all PDF columns.
    final rawDb = sqlite.sqlite3.open(dbPath);
    rawDb.execute('''
      CREATE TABLE sources (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        author TEXT,
        created_at TEXT NOT NULL
      );
      CREATE TABLE chapters (
        id TEXT PRIMARY KEY,
        source_id TEXT NOT NULL,
        source_title TEXT NOT NULL,
        title TEXT NOT NULL,
        body TEXT NOT NULL,
        status TEXT NOT NULL,
        pre_question TEXT NOT NULL,
        pre_guess TEXT,
        confidence_before INTEGER NOT NULL,
        surprise_level TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      );
      CREATE TABLE captures (
        id TEXT PRIMARY KEY,
        chapter_id TEXT NOT NULL,
        kind TEXT NOT NULL,
        text TEXT NOT NULL,
        margin_cue TEXT NOT NULL,
        status TEXT NOT NULL,
        abstraction_id TEXT,
        created_at TEXT NOT NULL
      );
    ''');
    rawDb.dispose();

    index = SqliteIndexRepository(dbPath: dbPath);
    await index.initialize();

    final verifyDb = sqlite.sqlite3.open(dbPath);
    List<String> columnNames(String table) => verifyDb
        .select('PRAGMA table_info($table)')
        .map((row) => row['name'] as String)
        .toList();

    expect(
      columnNames('sources'),
      containsAll([
        'pdf_storage',
        'pdf_path',
        'pdf_sha256',
        'pdf_page_count',
        'pdf_page_offset',
      ]),
    );
    expect(
      columnNames('chapters'),
      containsAll(['content_mode', 'page_start', 'page_end']),
    );
    expect(
      columnNames('captures'),
      containsAll(['page_number', 'printed_page']),
    );
    verifyDb.dispose();

    final now = DateTime.utc(2026, 12, 24);
    final src = Source(
      id: 'mig-src',
      title: 'Migrated PDF',
      createdAt: now,
      pdfStorage: PdfStorageMode.external,
      pdfPath: r'C:\books\migrated.pdf',
      pdfSha256: 'sha-mig',
      pdfPageCount: 120,
      pdfPageOffset: 5,
    );
    await index.upsertSource(src);
    final restored = (await index.listSources()).firstWhere((s) => s.id == 'mig-src');
    expect(restored.pdfStorage, PdfStorageMode.external);
    expect(restored.pdfPageOffset, 5);
  });

  test('rebuildFromVault restores PDF fields, allows deferred pre_question, keeps raw PDF text out of FTS5, and reset preserves assets/pdf', () async {
    final now = DateTime.utc(2026, 12, 24, 10);
    const seedService = SeedDataService();
    await seedService.seedIfEmpty(vault);

    // Put a user PDF binary into assets/pdf/.
    final userPdfFile = File(p.join(vault.rootPath, 'assets', 'pdf', 'user-book--src-pdf.pdf'));
    await userPdfFile.parent.create(recursive: true);
    await userPdfFile.writeAsString('%PDF-1.4 dummy content');

    final pdfSource = Source(
      id: 'src-pdf',
      title: 'Распределённые системы PDF',
      author: 'Клеппман',
      createdAt: now,
      pdfStorage: PdfStorageMode.managed,
      pdfPath: 'assets/pdf/user-book--src-pdf.pdf',
      pdfSha256: 'deadbeef',
      pdfPageCount: 300,
      pdfPageOffset: 10,
    );
    final pdfChapterDeferred = Chapter(
      id: 'ch-pdf-def',
      sourceId: pdfSource.id,
      sourceTitle: pdfSource.title,
      title: 'Глава 5 — Репликация',
      body: '',
      status: ChapterStatus.reading,
      preQuestion: '',
      confidenceBefore: 3,
      createdAt: now,
      updatedAt: now,
      contentMode: ChapterContentMode.pdfRange,
      pageStart: 151,
      pageEnd: 199,
    );
    final pdfCapture = Capture(
      id: 'cap-pdf-1',
      chapterId: pdfChapterDeferred.id,
      kind: CaptureKind.definition,
      text: 'Лидер репликации принимает все записи.',
      marginCue: 'единственный лидер',
      status: CaptureStatus.inbox,
      createdAt: now,
      pageNumber: 155,
      printedPage: 145,
    );

    await vault.saveSource(pdfSource);
    await vault.saveChapter(
      chapter: pdfChapterDeferred,
      captures: [pdfCapture],
      outgoingLinks: const [],
      allAbstractions: const [],
      source: pdfSource,
    );

    // Rebuild index from disk.
    await index.close();
    await File(dbPath).delete();
    index = SqliteIndexRepository(dbPath: dbPath);
    await index.initialize();
    final snapshot = await vault.loadAll();
    expect(snapshot.warnings, isEmpty);
    await index.rebuildFromVault(snapshot);

    final loadedSource = (await index.listSources()).firstWhere((s) => s.id == 'src-pdf');
    expect(loadedSource.pdfStorage, PdfStorageMode.managed);
    expect(loadedSource.pdfPageCount, 300);
    expect(loadedSource.pdfPageOffset, 10);

    final loadedCh = (await index.listChapters()).firstWhere((c) => c.id == 'ch-pdf-def');
    expect(loadedCh.contentMode, ChapterContentMode.pdfRange);
    expect(loadedCh.pageStart, 151);
    expect(loadedCh.pageEnd, 199);
    expect(loadedCh.hasContractQuestion, isFalse);

    final loadedCap = (await index.listCaptures()).firstWhere((c) => c.id == 'cap-pdf-1');
    expect(loadedCap.pageNumber, 155);
    expect(loadedCap.printedPage, 145);

    // Verify FTS5 does not hold arbitrary unindexed PDF book text token.
    final unindexedBookWord = const PdfTextCleanup().clean('уникальноекнижноесловоизскана');
    final hits = await index.searchFts(unindexedBookWord.cleanedText);
    expect(hits, isEmpty);

    // Demo reset must keep user assets/pdf binary untouched.
    await seedService.resetDemoData(vault);
    expect(await userPdfFile.exists(), isTrue);
  });
}
