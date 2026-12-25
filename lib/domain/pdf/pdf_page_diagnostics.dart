import 'dart:math' as math;

import '../repositories/pdf_document_service.dart';
import 'pdf_text_cleanup.dart';

/// Diagnostic classification for an extracted PDF page text layer.
enum PdfLayerStatus {
  good,
  noisy,
  garbled,
  likelyScan,
}

/// Metrics and diagnostic status for a single PDF page.
class PdfPageDiagnosticReport {
  const PdfPageDiagnosticReport({
    required this.pageNumber,
    required this.status,
    required this.charCount,
    required this.wordCount,
    required this.lineCount,
    required this.replacementCharCount,
    required this.hyphenBreakCount,
    required this.shortLineWrapCount,
    required this.cyrillicRatio,
    required this.latinRatio,
    required this.isLikelyScan,
    this.imageCount,
    this.softHyphenArtifactCount = 0,
    this.unresolvedFonts = const [],
    this.looksLikeLatin1Mojibake = false,
  });

  final int pageNumber;
  final PdfLayerStatus status;
  final int charCount;
  final int wordCount;
  final int lineCount;
  final int replacementCharCount;
  final int hyphenBreakCount;
  final int shortLineWrapCount;
  final double cyrillicRatio;
  final double latinRatio;
  final bool isLikelyScan;
  final int? imageCount;
  final int softHyphenArtifactCount;
  final List<String> unresolvedFonts;
  final bool looksLikeLatin1Mojibake;

  bool get hasUnresolvedFonts => unresolvedFonts.isNotEmpty;
}

/// Aggregated report over evenly sampled pages of a PDF book or chapter range.
class PdfBookDiagnosticReport {
  const PdfBookDiagnosticReport({
    required this.sampledPages,
    required this.totalPages,
    required this.markdownReport,
  });

  final List<PdfPageDiagnosticReport> sampledPages;
  final int totalPages;
  final String markdownReport;

  int countByStatus(PdfLayerStatus status) =>
      sampledPages.where((p) => p.status == status).length;
}

/// Draft chapter generated from a PDF TOC/bookmark node with clamped bounds.
class PdfTocDraft {
  const PdfTocDraft({
    required this.title,
    required this.pageStart,
    required this.pageEnd,
    required this.depth,
  });

  final String title;
  final int pageStart;
  final int pageEnd;
  final int depth;
}

/// Builds evenly clamped chapter ranges from nested PDF outline items.
List<PdfTocDraft> buildTocChapterDrafts(
  List<PdfOutlineItem> outline,
  int pdfPageCount,
) {
  if (outline.isEmpty || pdfPageCount < 1) {
    return const [];
  }

  final flat = <({String title, int? page, int depth})>[];
  void visit(List<PdfOutlineItem> nodes, int depth) {
    for (final node in nodes) {
      flat.add((title: node.title.trim(), page: node.pageNumber, depth: depth));
      if (node.children.isNotEmpty) {
        visit(node.children, depth + 1);
      }
    }
  }

  visit(outline, 0);

  final drafts = <PdfTocDraft>[];
  for (var i = 0; i < flat.length; i++) {
    final item = flat[i];
    final start = item.page;
    if (start == null || start < 1 || start > pdfPageCount || item.title.isEmpty) {
      continue;
    }

    int? nextSameOrHigherPage;
    for (var j = i + 1; j < flat.length; j++) {
      final candidate = flat[j];
      final candPage = candidate.page;
      if (candidate.depth <= item.depth &&
          candPage != null &&
          candPage >= 1 &&
          candPage <= pdfPageCount) {
        nextSameOrHigherPage = candPage;
        break;
      }
    }

    final int pageEnd = nextSameOrHigherPage == null
        ? pdfPageCount
        : math.max(
            start,
            math.min(nextSameOrHigherPage - 1, pdfPageCount),
          );

    drafts.add(
      PdfTocDraft(
        title: item.title,
        pageStart: start,
        pageEnd: pageEnd,
        depth: item.depth,
      ),
    );
  }
  return drafts;
}

/// Pure-Dart evaluator for PDF page text layer quality and layout breaks.
class PdfPageDiagnostics {
  const PdfPageDiagnostics({
    this.cleanup = const PdfTextCleanup(),
  });

  final PdfTextCleanup cleanup;

  static final RegExp _nonWhitespaceRegex = RegExp(r'\S');
  static final RegExp _wordRegex = RegExp(r'[a-zA-Zа-яА-ЯёЁ0-9]+');
  static final RegExp _explicitHyphenBreakRegex = RegExp(
    r'(?:[a-zA-Zа-яА-ЯёЁ][-\u2010\u2011\u00AC]|\u00AD)[ \t]*\n|\u0002',
  );
  static final RegExp _notSignBreakArtifactRegex = RegExp(
    r'(?:[a-zA-Zа-яА-ЯёЁ]\u00AC[ \t]*\n[ \t]*[a-zA-Zа-яА-ЯёЁ]|[a-zA-Zа-яА-ЯёЁ]{2,}\u00AC[ \t]*[a-zA-Zа-яА-ЯёЁ])',
  );
  static final RegExp _cyrillicRegex = RegExp(r'[а-яА-ЯёЁ]');
  static final RegExp _latinRegex = RegExp(r'[a-zA-Z]');
  static final RegExp _sentenceEndRegex = RegExp(r'[.!?…:;]$');

  PdfPageDiagnosticReport analyzePage({
    required int pageNumber,
    required String rawText,
    String? cleanedText,
    int? imageCount,
    bool? hasTextLayer,
    List<String> unresolvedFonts = const [],
  }) {
    final normalizedRaw = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final effectiveCleaned =
        cleanedText ?? cleanup.clean(normalizedRaw).cleanedText;

    final charCount = _nonWhitespaceRegex.allMatches(effectiveCleaned).length;
    final wordCount = _wordRegex.allMatches(effectiveCleaned).length;

    final nonEmptyLines = normalizedRaw
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList(growable: false);
    final lineCount = nonEmptyLines.length;

    var ufffdCount = 0;
    var puaOrControlCount = 0;
    var stxHyphenCount = 0;
    for (final rune in normalizedRaw.runes) {
      if (rune == 0xFFFD) {
        ufffdCount++;
      } else if (rune == 0x0002) {
        // Count PDFium's soft-hyphen STX sentinel separately from true garbling.
        stxHyphenCount++;
      } else if (_isSuspiciousPuaOrControl(rune)) {
        puaOrControlCount++;
      }
    }
    final replacementCharCount = ufffdCount + puaOrControlCount;
    final notSignArtifactCount =
        _notSignBreakArtifactRegex.allMatches(normalizedRaw).length;
    final softHyphenArtifactCount = stxHyphenCount + notSignArtifactCount;

    final hyphenBreakCount = _explicitHyphenBreakRegex.allMatches(normalizedRaw).length;

    var shortLineWrapCount = 0;
    if (nonEmptyLines.length >= 2) {
      for (var i = 0; i + 1 < nonEmptyLines.length; i++) {
        final line = nonEmptyLines[i];
        if (line.length <= 45 && !_sentenceEndRegex.hasMatch(line)) {
          shortLineWrapCount++;
        }
      }
    }

    final cyrillicCount = _cyrillicRegex.allMatches(effectiveCleaned).length;
    final latinCount = _latinRegex.allMatches(effectiveCleaned).length;
    final totalLetters = cyrillicCount + latinCount;
    final cyrillicRatio =
        totalLetters == 0 ? 0.0 : cyrillicCount / totalLetters;
    final latinRatio = totalLetters == 0 ? 0.0 : latinCount / totalLetters;

    final isLikelyScan = charCount < 25 || hasTextLayer == false;
    final looksLikeLatin1Mojibake =
        PdfTextCleanup.looksLikeLatin1AsCp1251(normalizedRaw);

    final bool isGarbled = !isLikelyScan &&
        (ufffdCount >= 3 ||
            (charCount > 0 && ufffdCount / charCount >= 0.03) ||
            (replacementCharCount >= 5 &&
                charCount > 0 &&
                replacementCharCount / charCount >= 0.05) ||
            looksLikeLatin1Mojibake);

    final bool isNoisy = !isLikelyScan &&
        !isGarbled &&
        (hyphenBreakCount >= 3 ||
            softHyphenArtifactCount >= 3 ||
            shortLineWrapCount >= 5 ||
            (lineCount >= 6 && shortLineWrapCount / lineCount > 0.45));

    final PdfLayerStatus status;
    if (isLikelyScan) {
      status = PdfLayerStatus.likelyScan;
    } else if (isGarbled) {
      status = PdfLayerStatus.garbled;
    } else if (isNoisy) {
      status = PdfLayerStatus.noisy;
    } else {
      status = PdfLayerStatus.good;
    }

    return PdfPageDiagnosticReport(
      pageNumber: pageNumber,
      status: status,
      charCount: charCount,
      wordCount: wordCount,
      lineCount: lineCount,
      replacementCharCount: replacementCharCount,
      hyphenBreakCount: hyphenBreakCount,
      shortLineWrapCount: shortLineWrapCount,
      cyrillicRatio: cyrillicRatio,
      latinRatio: latinRatio,
      isLikelyScan: isLikelyScan,
      imageCount: imageCount,
      softHyphenArtifactCount: softHyphenArtifactCount,
      unresolvedFonts: List<String>.unmodifiable(unresolvedFonts),
      looksLikeLatin1Mojibake: looksLikeLatin1Mojibake,
    );
  }

  /// Generates up to [sampleLimit] evenly spaced page numbers across [startPage..endPage].
  static List<int> pickSamplePages({
    required int totalPages,
    int startPage = 1,
    int? endPage,
    int sampleLimit = 10,
  }) {
    if (totalPages < 1 || sampleLimit < 1) {
      return const [];
    }
    final start = startPage.clamp(1, totalPages);
    final end = (endPage ?? totalPages).clamp(start, totalPages);
    final span = end - start + 1;
    if (span <= sampleLimit) {
      return [for (var p = start; p <= end; p++) p];
    }
    final pages = <int>{};
    for (var i = 0; i < sampleLimit; i++) {
      final pos = start + ((i * (span - 1)) / (sampleLimit - 1)).round();
      pages.add(pos.clamp(start, end));
    }
    final sorted = pages.toList()..sort();
    return sorted;
  }

  /// Builds a concise Markdown diagnostic report over sampled extracted pages.
  PdfBookDiagnosticReport buildBookDiagnosticReport({
    required String title,
    required int totalPages,
    required List<PdfExtractedPageText> extractedPages,
  }) {
    final reports = extractedPages
        .map(
          (page) => analyzePage(
            pageNumber: page.pageNumber,
            rawText: page.rawText,
            imageCount: page.imageCount,
            hasTextLayer: page.hasTextLayer,
            unresolvedFonts: page.unresolvedFonts,
          ),
        )
        .toList(growable: false)
      ..sort((a, b) => a.pageNumber.compareTo(b.pageNumber));

    final unresolvedSet = <String>{
      for (final r in reports) ...r.unresolvedFonts,
    };

    final goodCount =
        reports.where((r) => r.status == PdfLayerStatus.good).length;
    final noisyCount =
        reports.where((r) => r.status == PdfLayerStatus.noisy).length;
    final garbledCount =
        reports.where((r) => r.status == PdfLayerStatus.garbled).length;
    final scanCount =
        reports.where((r) => r.status == PdfLayerStatus.likelyScan).length;

    final avgCyrillic = reports.isEmpty
        ? 0.0
        : reports.fold<double>(0, (s, r) => s + r.cyrillicRatio) /
            reports.length;
    final avgLatin = reports.isEmpty
        ? 0.0
        : reports.fold<double>(0, (s, r) => s + r.latinRatio) / reports.length;

    final buffer = StringBuffer()
      ..writeln('# Диагностика текстового слоя PDF: $title')
      ..writeln('- Всего страниц в документе: $totalPages')
      ..writeln('- Проверено страниц (выборка): ${reports.length}')
      ..writeln(
        '- Сводка: хороший=$goodCount, шумный=$noisyCount, битая кодировка=$garbledCount, скан/пустая=$scanCount',
      )
      ..writeln(
        '- Доля кириллицы/латиницы (от всех букв кириллица + латиница): ${(avgCyrillic * 100).round()}% / ${(avgLatin * 100).round()}%',
      );
    if (unresolvedSet.isNotEmpty) {
      final sortedFonts = unresolvedSet.toList()..sort();
      buffer.writeln('- Ненайденные шрифты: ${sortedFonts.join(', ')}');
    }
    buffer
      ..writeln()
      ..writeln('| Стр. | Статус | Символов | Слов | Переносов (-\\n) | Рваных строк | Бит./PUA | Кир./Лат. (букв) |')
      ..writeln('|---|---|---|---|---|---|---|---|');

    for (final r in reports) {
      final imgSuffix =
          r.imageCount != null ? ' (изобр.: ${r.imageCount})' : '';
      buffer.writeln(
        '| ${r.pageNumber} | ${_statusLabel(r.status)}$imgSuffix | ${r.charCount} | ${r.wordCount} | ${r.hyphenBreakCount} | ${r.shortLineWrapCount} | ${r.replacementCharCount} | ${(r.cyrillicRatio * 100).round()}% / ${(r.latinRatio * 100).round()}% |',
      );
    }

    return PdfBookDiagnosticReport(
      sampledPages: reports,
      totalPages: totalPages,
      markdownReport: buffer.toString(),
    );
  }

  static bool _isSuspiciousPuaOrControl(int rune) {
    final isC0Control =
        rune < 0x20 && rune != 0x09 && rune != 0x0A && rune != 0x0D && rune != 0x02;
    final isPua = rune >= 0xE000 && rune <= 0xF8FF;
    return isC0Control || isPua;
  }

  static String _statusLabel(PdfLayerStatus status) {
    return switch (status) {
      PdfLayerStatus.good => 'Хороший слой',
      PdfLayerStatus.noisy => 'Шумный / нужны правки',
      PdfLayerStatus.garbled => 'Битая кодировка',
      PdfLayerStatus.likelyScan => 'Скан / пустой слой',
    };
  }
}
