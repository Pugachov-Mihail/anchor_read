import 'package:anchor_read/app.dart';
import 'package:anchor_read/domain/entities/capture.dart';
import 'package:anchor_read/domain/entities/chapter.dart';
import 'package:anchor_read/domain/entities/source.dart';
import 'package:anchor_read/domain/repositories/pdf_document_service.dart';
import 'package:anchor_read/domain/services/anchor_read_engine.dart';
import 'package:anchor_read/presentation/screens/blind_closure_screen.dart';
import 'package:anchor_read/presentation/screens/help_guide_screen.dart';
import 'package:anchor_read/presentation/screens/self_check_reveal_screen.dart';
import 'package:anchor_read/presentation/widgets/pdf_import_dialog.dart';
import 'package:anchor_read/presentation/widgets/pdf_reader_pane.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../data/sqlite_test_helper.dart';
import 'test_fakes.dart';

void main() {
  setUpAll(configureSqliteForTests);

  Widget buildFakeViewer(
    BuildContext context,
    String filePath,
    dynamic controller,
    dynamic params,
    int initialPageNumber,
  ) {
    return Container(
      key: ValueKey('fake_pdf_canvas_$initialPageNumber'),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(16),
      child: Text('FakePDF($initialPageNumber): ${p.basename(filePath)}'),
    );
  }

  testWidgets(
    'PDF chapter workflow: open viewer, diagnostics, capture, blind closure unmounts PdfReaderPane, reveal jumps back to PDF page',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const vaultPath = '/memory-vault';
      const relPdf = 'assets/pdf/systems-book--src-pdf-1.pdf';
      final resolvedPdf = p.join(vaultPath, relPdf);

      final vault = InMemoryVaultRepository();
      final pdfStorage = FakePdfVaultStorage({resolvedPdf});

      final now = DateTime.utc(2026, 12, 24, 12);
      final pdfSource = Source(
        id: 'src-pdf-1',
        title: 'Системный дизайн',
        createdAt: now,
        pdfStorage: PdfStorageMode.managed,
        pdfPath: relPdf,
        pdfSha256: 'sha-sys',
        pdfPageCount: 80,
        pdfPageOffset: 14,
      );
      final pdfChapter = Chapter(
        id: 'ch-pdf-1',
        sourceId: pdfSource.id,
        sourceTitle: pdfSource.title,
        title: 'Глава 2 — Изоляция',
        body: '',
        status: ChapterStatus.reading,
        preQuestion: 'Как изоляция снимков работает без блокировки читателей?',
        confidenceBefore: 4,
        createdAt: now,
        updatedAt: now,
        contentMode: ChapterContentMode.pdfRange,
        pageStart: 19,
        pageEnd: 30,
      );

      await vault.saveSource(pdfSource);
      await vault.saveChapter(
        chapter: pdfChapter,
        captures: const [],
        outgoingLinks: const [],
        allAbstractions: const [],
        source: pdfSource,
      );

      final fakePdf = FakePdfDocumentService();
      fakePdf.metadataByPath[resolvedPdf] = PdfDocumentMetadata(
        filePath: resolvedPdf,
        fileSizeBytes: 1500,
        pageCount: 80,
        sha256: 'sha-sys',
      );
      fakePdf.pagesByPath[resolvedPdf] = {
        19: const PdfExtractedPageText(
          pageNumber: 19,
          rawText:
              'Сним-\nки состояний гарантируют чита-\nтелям стабильное видение данных без очере-\nдей на запись.',
          imageCount: 0,
          hasTextLayer: true,
        ),
        20: const PdfExtractedPageText(
          pageNumber: 20,
          rawText:
              'Следующая страница с достаточным объёмом текста для проверки.',
          imageCount: 0,
          hasTextLayer: true,
        ),
      };

      final testSetup = buildTestOverrides(
        vaultOverride: vault,
        vaultPathOverride: vaultPath,
        pdfService: fakePdf,
        pdfVaultStorage: pdfStorage,
        pdfViewerFactory: buildFakeViewer,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: testSetup.overrides,
          child: const AnchorReadApp(),
        ),
      );
      await tester.pumpAndSettle();

      testSetup.controller.selectSource(pdfSource.id);
      await tester.pumpAndSettle();

      // Opens on pageStart=19 with printed page 19-14=5.
      expect(find.byType(PdfReaderPane), findsOneWidget);
      expect(find.byKey(const ValueKey('fake_pdf_canvas_19')), findsOneWidget);
      expect(find.textContaining('кн. 5'), findsOneWidget);

      // Toggle diagnostics panel and verify metrics display.
      await tester.tap(find.byKey(const Key('pdf_diagnostics_toggle_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pdf_diagnostics_panel')), findsOneWidget);
      expect(find.textContaining('Переносов:'), findsOneWidget);

      // Capture page 19 text via fallback button.
      await tester.tap(find.byKey(const Key('insert_full_pdf_page_text_btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('PDF стр. 19 (кн. 5)'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('capture_cue_field')),
        'снимок без очередей',
      );
      await tester.ensureVisible(find.byKey(const Key('capture_save_btn')));
      await tester.tap(find.byKey(const Key('capture_save_btn')));
      await tester.pumpAndSettle();

      expect(testSetup.controller.state.captures.first.pageNumber, 19);
      expect(testSetup.controller.state.captures.first.printedPage, 5);

      // Clear transient save SnackBar so it does not cover the finish button.
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // Navigate to page 20 before entering BlindClosure.
      await tester.tap(find.byTooltip('Следующая страница'));
      await tester.pumpAndSettle();
      expect(find.textContaining('кн. 6'), findsOneWidget);

      // Enter BlindClosure: PdfReaderPane must be physically unmounted (even offstage).
      await tester.ensureVisible(find.byKey(const Key('finish_chapter_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('finish_chapter_btn')));
      await tester.pumpAndSettle();

      expect(find.byType(BlindClosureScreen), findsOneWidget);
      expect(find.byType(PdfReaderPane, skipOffstage: false), findsNothing);
      expect(find.text('снимок без очередей'), findsOneWidget);

      // Save own reflection -> SelfCheckRevealScreen shows page badge "стр. 5".
      await tester.enterText(
        find.byKey(const Key('blind_reflection_field')),
        'Читатель работает со своим снимком данных отдельно от текущих записей.',
      );
      await tester.ensureVisible(
        find.byKey(const Key('blind_save_reflection_btn')),
      );
      await tester.tap(find.byKey(const Key('blind_save_reflection_btn')));
      await tester.pumpAndSettle();

      expect(find.byType(SelfCheckRevealScreen), findsOneWidget);
      final savedCap = testSetup.controller.state.captures.firstWhere(
        (c) => c.chapterId == pdfChapter.id,
      );
      final jumpBadgeFinder =
          find.byKey(Key('jump_to_pdf_page_${savedCap.id}'));
      expect(jumpBadgeFinder, findsOneWidget);

      // Clicking the badge jumps reader back to page 19.
      await tester.tap(jumpBadgeFinder);
      await tester.pumpAndSettle();

      expect(find.byType(PdfReaderPane), findsOneWidget);
      expect(find.byKey(const ValueKey('fake_pdf_canvas_19')), findsOneWidget);
    },
  );

  testWidgets(
    'Missing PDF shows Relink CTA without crash or note loss, scan page shows scan warning, deferred contract blocks capture until saved',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const vaultPath = '/memory-vault';
      const relScanPdf = 'assets/pdf/scan-book--src-scan.pdf';
      final resolvedScanPdf = p.join(vaultPath, relScanPdf);

      final vault = InMemoryVaultRepository();
      // Only scan PDF exists; missing external PDF is intentionally absent.
      final pdfStorage = FakePdfVaultStorage({resolvedScanPdf});

      final now = DateTime.utc(2026, 12, 24, 14);
      final missingSrc = Source(
        id: 'src-miss',
        title: 'Пропавший PDF',
        createdAt: now,
        pdfStorage: PdfStorageMode.external,
        pdfPath: '/missing/does-not-exist.pdf',
        pdfPageCount: 25,
      );
      final missCh = Chapter(
        id: 'ch-miss',
        sourceId: missingSrc.id,
        sourceTitle: missingSrc.title,
        title: 'Глава пропавшего файла',
        body: '',
        status: ChapterStatus.reading,
        preQuestion: 'Что здесь?',
        confidenceBefore: 3,
        createdAt: now,
        updatedAt: now,
        contentMode: ChapterContentMode.pdfRange,
        pageStart: 1,
        pageEnd: 5,
      );

      final scanSrc = Source(
        id: 'src-scan',
        title: 'Скан и пакетный импорт',
        createdAt: now,
        pdfStorage: PdfStorageMode.managed,
        pdfPath: relScanPdf,
        pdfSha256: 'sha-scan',
        pdfPageCount: 15,
      );
      final deferredCh = Chapter(
        id: 'ch-deferred',
        sourceId: scanSrc.id,
        sourceTitle: scanSrc.title,
        title: 'Глава с отложенным вопросом',
        body: '',
        status: ChapterStatus.reading,
        preQuestion: '',
        confidenceBefore: 3,
        createdAt: now,
        updatedAt: now,
        contentMode: ChapterContentMode.pdfRange,
        pageStart: 1,
        pageEnd: 10,
      );

      await vault.saveSource(missingSrc);
      await vault.saveChapter(
        chapter: missCh,
        captures: const [],
        outgoingLinks: const [],
        allAbstractions: const [],
        source: missingSrc,
      );
      await vault.saveSource(scanSrc);
      await vault.saveChapter(
        chapter: deferredCh,
        captures: const [],
        outgoingLinks: const [],
        allAbstractions: const [],
        source: scanSrc,
      );

      final fakePdf = FakePdfDocumentService();
      fakePdf.metadataByPath[resolvedScanPdf] = PdfDocumentMetadata(
        filePath: resolvedScanPdf,
        fileSizeBytes: 512,
        pageCount: 15,
        sha256: 'sha-scan',
      );
      fakePdf.pagesByPath[resolvedScanPdf] = {
        1: const PdfExtractedPageText(
          pageNumber: 1,
          rawText: '12',
          imageCount: 1,
          hasTextLayer: false,
        ),
      };

      final testSetup = buildTestOverrides(
        vaultOverride: vault,
        vaultPathOverride: vaultPath,
        pdfService: fakePdf,
        pdfVaultStorage: pdfStorage,
        pdfViewerFactory: buildFakeViewer,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: testSetup.overrides,
          child: const AnchorReadApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to missing PDF source.
      testSetup.controller.selectSource(missingSrc.id);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('relink_pdf_btn')), findsOneWidget);
      expect(
        find.textContaining('Все ваши главы и зацепки полностью сохранены'),
        findsOneWidget,
      );

      // Switch to scan + deferred contract chapter.
      testSetup.controller.selectSource(scanSrc.id);
      await tester.pumpAndSettle();

      // Scan warning banner is shown.
      expect(find.byKey(const Key('pdf_scan_warning_banner')), findsOneWidget);

      // Deferred contract blocks save/blind-closure buttons in UI and domain engine.
      final saveBtn = tester.widget<FilledButton>(
        find.byKey(const Key('capture_save_btn')),
      );
      final finishBtn = tester.widget<FilledButton>(
        find.byKey(const Key('finish_chapter_btn')),
      );
      expect(saveBtn.onPressed, isNull);
      expect(finishBtn.onPressed, isNull);
      await expectLater(
        testSetup.controller.addCapture(
          chapterId: deferredCh.id,
          kind: CaptureKind.quote,
          text: 'Ручная цитата со скана',
          marginCue: 'проверка',
        ),
        throwsA(isA<DomainValidationException>()),
      );

      // Save deferred question -> controls unlock and manual scan capture succeeds.
      await tester.enterText(
        find.byKey(const Key('deferred_contract_question_field')),
        'Зачем разбирать эту главу?',
      );
      await tester.tap(find.byKey(const Key('save_deferred_contract_btn')));
      await tester.pumpAndSettle();

      final unlockedSaveBtn = tester.widget<FilledButton>(
        find.byKey(const Key('capture_save_btn')),
      );
      expect(unlockedSaveBtn.onPressed, isNotNull);

      await tester.enterText(
        find.byKey(const Key('capture_text_field')),
        'Цитата, введённая вручную со скана книги.',
      );
      await tester.enterText(
        find.byKey(const Key('capture_cue_field')),
        'ручной скан',
      );
      await tester.ensureVisible(find.byKey(const Key('capture_save_btn')));
      await tester.tap(find.byKey(const Key('capture_save_btn')));
      await tester.pumpAndSettle();
      expect(
        testSetup.controller.state.captures.any(
          (c) => c.chapterId == deferredCh.id && c.marginCue == 'ручной скан',
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'PDF layout has zero overflow at 360px and 900px widths; HelpGuideScreen includes PDF guide',
    (tester) async {
      const vaultPath = '/memory-vault';
      const relPdf = 'assets/pdf/resp--src-r.pdf';
      final resolvedPdf = p.join(vaultPath, relPdf);

      final vault = InMemoryVaultRepository();
      final pdfStorage = FakePdfVaultStorage({resolvedPdf});

      final now = DateTime.utc(2026, 12, 24);
      final src = Source(
        id: 'src-r',
        title: 'Книга для проверки ширины экрана',
        createdAt: now,
        pdfStorage: PdfStorageMode.managed,
        pdfPath: relPdf,
        pdfPageCount: 20,
      );
      final ch = Chapter(
        id: 'ch-r',
        sourceId: src.id,
        sourceTitle: src.title,
        title: 'Глава 1',
        body: '',
        status: ChapterStatus.reading,
        preQuestion: 'Какой главный тезис?',
        confidenceBefore: 3,
        createdAt: now,
        updatedAt: now,
        contentMode: ChapterContentMode.pdfRange,
        pageStart: 1,
        pageEnd: 10,
      );
      await vault.saveSource(src);
      await vault.saveChapter(
        chapter: ch,
        captures: const [],
        outgoingLinks: const [],
        allAbstractions: const [],
        source: src,
      );

      final fakePdf = FakePdfDocumentService();
      fakePdf.metadataByPath[resolvedPdf] = PdfDocumentMetadata(
        filePath: resolvedPdf,
        fileSizeBytes: 512,
        pageCount: 20,
        sha256: 'sha-r',
        outline: const [
          PdfOutlineItem(title: 'Часть 1', pageNumber: 1),
          PdfOutlineItem(title: 'Часть 2', pageNumber: 11),
        ],
      );

      for (final size in const [Size(360, 640), Size(900, 700)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        final testSetup = buildTestOverrides(
          vaultOverride: vault,
          vaultPathOverride: vaultPath,
          pdfService: fakePdf,
          pdfVaultStorage: pdfStorage,
          pdfViewerFactory: buildFakeViewer,
        );
        testSetup.fileService.nextPickedPdfPath = resolvedPdf;

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: testSetup.overrides,
            child: const AnchorReadApp(),
          ),
        );
        await tester.pumpAndSettle();

        if (size.width < 900) {
          // On compact shell open Читалка tab (index 3).
          await tester.tap(find.text('Читалка'));
          await tester.pumpAndSettle();
        }
        testSetup.controller.selectSource(src.id);
        await tester.pumpAndSettle();

        expect(find.byType(PdfReaderPane), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Toggle diagnostics inside PdfReaderPane at both widths.
        final diagBtn = find.byKey(const Key('pdf_diagnostics_toggle_btn'));
        await tester.ensureVisible(diagBtn);
        await tester.pumpAndSettle();
        await tester.tap(diagBtn);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Open PdfImportDialog and pick a file with TOC items.
        final importPdfBtn = find.byKey(const Key('import_pdf_btn'));
        await tester.ensureVisible(importPdfBtn);
        await tester.pumpAndSettle();
        await tester.tap(importPdfBtn);
        await tester.pumpAndSettle();
        expect(find.byType(PdfImportDialog), findsOneWidget);
        await tester.tap(find.byKey(const Key('pdf_pick_file_btn')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(find.byType(PdfImportDialog))).pop();
        await tester.pumpAndSettle();
      }
      tester.view.resetPhysicalSize();

      // Check HelpGuideScreen includes the new PDF section.
      tester.view.physicalSize = const Size(1100, 800);
      addTearDown(() => tester.view.resetPhysicalSize());
      final helpSetup = buildTestOverrides();
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: helpSetup.overrides,
          child: const AnchorReadApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nav_help_btn')));
      await tester.pumpAndSettle();
      expect(find.byType(HelpGuideScreen), findsOneWidget);
      expect(find.text('Работа с PDF'), findsWidgets);
    },
  );

  testWidgets(
    'PDF garbled/unresolved banners, PDF|Text toggle, explicit CP1251 repair, pinned page on capture, and import preflight',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const vaultPath = '/memory-vault';
      const relPdf = 'assets/pdf/broken-book--src-brk.pdf';
      final resolvedPdf = p.join(vaultPath, relPdf);

      final vault = InMemoryVaultRepository();
      final pdfStorage = FakePdfVaultStorage({resolvedPdf});
      final now = DateTime.utc(2026, 12, 25, 10);

      final src = Source(
        id: 'src-brk',
        title: 'Сложный PDF с кодировкой',
        createdAt: now,
        pdfStorage: PdfStorageMode.managed,
        pdfPath: relPdf,
        pdfSha256: 'sha-brk',
        pdfPageCount: 25,
        pdfPageOffset: 14,
      );
      final ch = Chapter(
        id: 'ch-brk',
        sourceId: src.id,
        sourceTitle: src.title,
        title: 'Глава про кодировку',
        body: '',
        status: ChapterStatus.reading,
        preQuestion: 'Как читать повреждённый PDF?',
        confidenceBefore: 3,
        createdAt: now,
        updatedAt: now,
        contentMode: ChapterContentMode.pdfRange,
        pageStart: 19,
        pageEnd: 25,
      );

      await vault.saveSource(src);
      await vault.saveChapter(
        chapter: ch,
        captures: const [],
        outgoingLinks: const [],
        allAbstractions: const [],
        source: src,
      );

      final fakePdf = FakePdfDocumentService();
      fakePdf.metadataByPath[resolvedPdf] = PdfDocumentMetadata(
        filePath: resolvedPdf,
        fileSizeBytes: 4096,
        pageCount: 25,
        sha256: 'sha-brk',
      );
      fakePdf.pagesByPath[resolvedPdf] = {
        19: const PdfExtractedPageText(
          pageNumber: 19,
          rawText: 'Ðàçóìíûé èíâåñòîð îáÿçà\u0002òåëüíî ÷èòàåò ãëàâó №1.',
          imageCount: 0,
          hasTextLayer: true,
          unresolvedFonts: ['DecorativeDropCap'],
        ),
        20: const PdfExtractedPageText(
          pageNumber: 20,
          rawText: 'Чистая следующая страница без проблем с кодировкой.',
          imageCount: 0,
          hasTextLayer: true,
        ),
      };

      final testSetup = buildTestOverrides(
        vaultOverride: vault,
        vaultPathOverride: vaultPath,
        pdfService: fakePdf,
        pdfVaultStorage: pdfStorage,
        pdfViewerFactory: buildFakeViewer,
      );
      testSetup.fileService.nextPickedPdfPath = resolvedPdf;

      await tester.pumpWidget(
        ProviderScope(
          overrides: testSetup.overrides,
          child: const AnchorReadApp(),
        ),
      );
      await tester.pumpAndSettle();

      testSetup.controller.selectSource(src.id);
      await tester.pumpAndSettle();

      // Garbled + unresolved fonts banners are both visible on page 19.
      expect(find.byKey(const Key('pdf_garbled_warning_banner')), findsOneWidget);
      expect(find.byKey(const Key('pdf_unresolved_fonts_banner')), findsOneWidget);
      expect(find.textContaining('DecorativeDropCap'), findsOneWidget);

      // Switch to Text fallback mode via banner button.
      await tester.tap(find.byKey(const Key('open_pdf_text_mode_from_garbled_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pdf_text_fallback_view')), findsOneWidget);

      // Opt-in CP1251 repair chip is shown and decodes mojibake cleanly only when toggled.
      expect(find.byKey(const Key('pdf_repair_cp1251_chip')), findsOneWidget);
      await tester.tap(find.byKey(const Key('pdf_repair_cp1251_chip')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Разумный инвестор'), findsOneWidget);

      // Insert full cleaned text from page 19, then flip to page 20 before saving:
      // captured pageNumber=19 and printedPage=5 must remain pinned to page 19.
      await tester.tap(find.byKey(const Key('insert_full_pdf_page_text_btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('PDF стр. 19 (кн. 5)'), findsOneWidget);

      await tester.tap(find.byTooltip('Следующая страница'));
      await tester.pumpAndSettle();
      expect(find.textContaining('кн. 6'), findsOneWidget);
      expect(find.textContaining('PDF стр. 19 (кн. 5)'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('capture_cue_field')),
        'фиксация страницы выделения',
      );
      await tester.ensureVisible(find.byKey(const Key('capture_save_btn')));
      await tester.tap(find.byKey(const Key('capture_save_btn')));
      await tester.pumpAndSettle();

      final savedCap = testSetup.controller.state.captures.firstWhere(
        (c) => c.marginCue == 'фиксация страницы выделения',
      );
      expect(savedCap.pageNumber, 19);
      expect(savedCap.printedPage, 5);

      // Verify PdfImportDialog preflight check renders cleanly on real sample.
      await tester.tap(find.byKey(const Key('import_pdf_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pdf_pick_file_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pdf_import_preflight_summary')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
