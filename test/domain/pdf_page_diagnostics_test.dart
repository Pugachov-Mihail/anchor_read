import 'package:anchor_read/domain/entities/source.dart';
import 'package:anchor_read/domain/pdf/pdf_page_diagnostics.dart';
import 'package:anchor_read/domain/repositories/pdf_document_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const diagnostics = PdfPageDiagnostics();

  group('PdfPageDiagnostics', () {
    test('classifies good, noisy, garbled, and likelyScan pages accurately', () {
      final good = diagnostics.analyzePage(
        pageNumber: 1,
        rawText:
            'Многоверсионное управление конкурентным доступом позволяет читателям работать со снимком состояния без блокировки писателей.',
      );
      expect(good.status, PdfLayerStatus.good);
      expect(good.isLikelyScan, isFalse);
      expect(good.cyrillicRatio, 1.0);
      expect(good.latinRatio, 0.0);

      final noisy = diagnostics.analyzePage(
        pageNumber: 2,
        rawText: 'Длин-\nный текст с боль-\nшим числом пере-\nносов и обры-\nвов строк.',
      );
      expect(noisy.status, PdfLayerStatus.noisy);
      expect(noisy.hyphenBreakCount, 4);

      final garbled = diagnostics.analyzePage(
        pageNumber: 3,
        rawText: 'Текст с битой кодировкой \uFFFD\uFFFD\uFFFD и сломанными глифами символов.',
      );
      expect(garbled.status, PdfLayerStatus.garbled);
      expect(garbled.replacementCharCount, greaterThanOrEqualTo(3));

      // 1-2 PUA icons (e.g., decorative bullets) on a healthy page should NOT falsely mark garbled.
      final withTwoPuaBullets = diagnostics.analyzePage(
        pageNumber: 4,
        rawText:
            '\uE001 Первый полноценный тезис достаточно длинного академического текста на странице.\n'
            '\uE002 Второй полноценный тезис без проблем с кодировкой шрифта.',
      );
      expect(withTwoPuaBullets.status, isNot(PdfLayerStatus.garbled));

      final scanShort = diagnostics.analyzePage(
        pageNumber: 5,
        rawText: '  12 \n',
        imageCount: 1,
      );
      expect(scanShort.status, PdfLayerStatus.likelyScan);
      expect(scanShort.isLikelyScan, isTrue);

      final noLayer = diagnostics.analyzePage(
        pageNumber: 6,
        rawText: 'Формально непустая строка для проверки флага отсутствия слоя.',
        hasTextLayer: false,
      );
      expect(noLayer.status, PdfLayerStatus.likelyScan);
      expect(noLayer.isLikelyScan, isTrue);
    });

    test('computes cyrillicRatio + latinRatio relative to letters only (0.0 when empty)', () {
      final empty = diagnostics.analyzePage(pageNumber: 1, rawText: '12345 — !!!');
      expect(empty.cyrillicRatio, 0.0);
      expect(empty.latinRatio, 0.0);

      final mixed = diagnostics.analyzePage(
        pageNumber: 2,
        rawText: 'АБВ abc — система архитектура тест слово',
      );
      expect(mixed.cyrillicRatio + mixed.latinRatio, closeTo(1.0, 0.0001));
    });

    test('Source.computePrintedPage returns null when pdfPage <= pdfPageOffset', () {
      final source = Source(
        id: 'src-offset',
        title: 'Книга',
        createdAt: DateTime.utc(2026, 12, 24),
        pdfStorage: PdfStorageMode.managed,
        pdfPath: 'assets/pdf/kniga__src-offset.pdf',
        pdfPageCount: 200,
        pdfPageOffset: 14,
      );

      expect(source.computePrintedPage(1), isNull);
      expect(source.computePrintedPage(14), isNull);
      expect(source.computePrintedPage(15), 1);
      expect(source.computePrintedPage(19), 5);
    });

    test('buildTocChapterDrafts filters null/out-of-range items and clamps pageEnd safely', () {
      final drafts = buildTocChapterDrafts(
        const [
          PdfOutlineItem(title: 'Битая ссылка null', pageNumber: null),
          PdfOutlineItem(title: 'За пределами', pageNumber: 99),
          PdfOutlineItem(
            title: 'Глава 1',
            pageNumber: 3,
            children: [
              PdfOutlineItem(title: 'Раздел 1.1', pageNumber: 5),
            ],
          ),
          PdfOutlineItem(title: 'Глава 2 (ошибка порядка)', pageNumber: 2),
          PdfOutlineItem(title: 'Глава 3', pageNumber: 12),
        ],
        20,
      );

      expect(drafts.length, 4);
      expect(drafts[0].title, 'Глава 1');
      // Next same-or-higher node has pageNumber 2 -> clamped to max(start=3, min(1, 20)) = 3.
      expect(drafts[0].pageStart, 3);
      expect(drafts[0].pageEnd, 3);
      expect(drafts[1].title, 'Раздел 1.1');
      expect(drafts[1].depth, 1);
      // Next same-or-higher (depth 0) is Глава 2 at page 2 -> clamped to 5.
      expect(drafts[1].pageEnd, 5);
      expect(drafts[2].title, 'Глава 2 (ошибка порядка)');
      expect(drafts[2].pageStart, 2);
      expect(drafts[2].pageEnd, 11);
      expect(drafts[3].title, 'Глава 3');
      expect(drafts[3].pageStart, 12);
      expect(drafts[3].pageEnd, 20);
    });

    test('pickSamplePages and buildBookDiagnosticReport generate Markdown summary', () {
      final sample = PdfPageDiagnostics.pickSamplePages(
        totalPages: 100,
        sampleLimit: 10,
      );
      expect(sample.length, 10);
      expect(sample.first, 1);
      expect(sample.last, 100);

      final report = diagnostics.buildBookDiagnosticReport(
        title: 'Тестовая книга',
        totalPages: 100,
        extractedPages: const [
          PdfExtractedPageText(
            pageNumber: 1,
            rawText: 'Нормальный русский текст с достаточным числом символов для анализа.',
            imageCount: 0,
            hasTextLayer: true,
          ),
          PdfExtractedPageText(
            pageNumber: 100,
            rawText: '',
            imageCount: 1,
            hasTextLayer: false,
          ),
        ],
      );
      expect(report.countByStatus(PdfLayerStatus.good), 1);
      expect(report.countByStatus(PdfLayerStatus.likelyScan), 1);
      expect(report.markdownReport, contains('# Диагностика текстового слоя PDF: Тестовая книга'));
      expect(report.markdownReport, contains('| Стр. | Статус |'));
    });

    test('excludes \\u0002 from replacementCharCount and does not force garbled on unresolvedFonts alone', () {
      final withStx = diagnostics.analyzePage(
        pageNumber: 35,
        rawText: 'Разумный инвестор обяза\u0002тельно изучает приум\u0002ножение и по\u0002нятия.\n'
            'Читатель приоб¬ \r\nретал долгосрочные бумаги без спекуляции.',
        unresolvedFonts: const ['LogoDecorative'],
      );
      expect(withStx.replacementCharCount, 0);
      expect(withStx.softHyphenArtifactCount, 4);
      expect(withStx.hasUnresolvedFonts, isTrue);
      expect(withStx.status, isNot(PdfLayerStatus.garbled));

      final healthyUnresolved = diagnostics.analyzePage(
        pageNumber: 4,
        rawText:
            'Абсолютно нормальный читаемый русский текст главы достаточной длины для проверки статуса страницы.',
        unresolvedFonts: const ['LogoDecorative'],
      );
      expect(healthyUnresolved.status, PdfLayerStatus.good);
      expect(healthyUnresolved.unresolvedFonts, ['LogoDecorative']);

      final mojibakePage = diagnostics.analyzePage(
        pageNumber: 5,
        rawText: 'Ðàçóìíûé èíâåñòîð ñ áèòîé êîäèðîâêîé è äëèííûì îïèñàíèåì.',
      );
      expect(mojibakePage.looksLikeLatin1Mojibake, isTrue);
      expect(mojibakePage.status, PdfLayerStatus.garbled);

      final report = diagnostics.buildBookDiagnosticReport(
        title: 'Книга со шрифтами',
        totalPages: 10,
        extractedPages: const [
          PdfExtractedPageText(
            pageNumber: 4,
            rawText:
                'Абсолютно нормальный читаемый русский текст главы достаточной длины для проверки статуса страницы.',
            unresolvedFonts: ['LogoDecorative'],
          ),
        ],
      );
      expect(
        report.markdownReport,
        contains('- Ненайденные шрифты: LogoDecorative'),
      );
    });
  });
}
