import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../domain/repositories/pdf_document_service.dart';
import 'pdf_font_fallback_resolver.dart';

/// PDFium-backed implementation of [PdfDocumentService] using `pdfrx`,
/// streamed SHA-256 hashing, and shared [PdfFontManager] font warmup so
/// non-embedded Cyrillic Type1/TrueType PDFs extract without clipped characters.
class PdfrxDocumentService implements PdfDocumentService {
  const PdfrxDocumentService({this.fontManager});

  final PdfFontManager? fontManager;

  @override
  Future<String> computeSha256(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('PDF-файл не найден.', filePath);
    }
    final sink = _SingleDigestSink();
    final input = sha256.startChunkedConversion(sink);
    await for (final chunk in file.openRead()) {
      input.add(chunk);
    }
    input.close();
    return sink.digest.toString();
  }

  @override
  Future<PdfDocumentMetadata> inspectDocument(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('PDF-файл не найден.', filePath);
    }
    final fileSizeBytes = await file.length();
    final digest = await computeSha256(filePath);

    await pdfrxFlutterInitialize();
    final doc = await PdfDocument.openFile(filePath);
    try {
      final rawOutline = await doc.loadOutline();
      return PdfDocumentMetadata(
        filePath: filePath,
        fileSizeBytes: fileSizeBytes,
        pageCount: doc.pages.length,
        sha256: digest,
        outline: _mapOutline(rawOutline),
      );
    } finally {
      await doc.dispose();
    }
  }

  @override
  Future<List<PdfOutlineItem>> extractOutline(String filePath) async {
    await pdfrxFlutterInitialize();
    final doc = await PdfDocument.openFile(filePath);
    try {
      final rawOutline = await doc.loadOutline();
      return _mapOutline(rawOutline);
    } finally {
      await doc.dispose();
    }
  }

  @override
  Future<PdfExtractedPageText> extractPageText(
    String filePath,
    int pageNumber,
  ) async {
    final pages = await extractSampledPagesText(filePath, [pageNumber]);
    if (pages.isEmpty) {
      return PdfExtractedPageText(
        pageNumber: pageNumber,
        rawText: '',
        imageCount: 0,
        hasTextLayer: false,
      );
    }
    return pages.first;
  }

  @override
  Future<List<PdfExtractedPageText>> extractPageRangeText(
    String filePath, {
    required int startPage,
    required int endPage,
  }) async {
    if (endPage < startPage) {
      return const [];
    }
    final requested = [for (var p = startPage; p <= endPage; p++) p];
    return extractSampledPagesText(filePath, requested);
  }

  @override
  Future<List<PdfExtractedPageText>> extractSampledPagesText(
    String filePath,
    List<int> pageNumbers,
  ) async {
    if (pageNumbers.isEmpty) {
      return const [];
    }
    await pdfrxFlutterInitialize();
    final usesSharedManager = fontManager == null;
    final fm = fontManager ?? AppPdfFontManager.instance.fontManager;
    if (usesSharedManager) {
      await AppPdfFontManager.instance.ensureStandardFontsWarmed();
    } else {
      await fm.prepare();
    }

    Future<
        ({
          PdfDocument doc,
          StreamSubscription<PdfDocumentEvent> sub,
          List<PdfFontQuery> discovered,
        })> openWatched() async {
      final doc = await PdfDocument.openFile(filePath);
      final discovered = <PdfFontQuery>[];
      // Subscribe before touching any pages so missing-font events are captured.
      final sub = doc.events.listen((event) {
        if (event is PdfDocumentMissingFontsEvent) {
          discovered.addAll(event.missingFonts);
        }
      });
      return (doc: doc, sub: sub, discovered: discovered);
    }

    var session = await openWatched();
    final checkedQueryKeys = <String>{};
    final unresolvedFaces = <String>{};

    try {
      final total = session.doc.pages.length;
      final uniqueValidPages = pageNumbers
          .where((p) => p >= 1 && p <= total)
          .toSet()
          .toList()
        ..sort();
      if (uniqueValidPages.isEmpty) {
        return const [];
      }

      final results = <PdfExtractedPageText>[];
      for (final pageNumber in uniqueValidPages) {
        var sliceStart = session.discovered.length;
        var extracted = await _extractSinglePage(session.doc, pageNumber);
        // Yield a turn so queued broadcast MissingFonts events flush completely.
        await Future<void>.delayed(Duration.zero);

        final recentQueries = session.discovered.sublist(sliceStart);
        final newQueries = <PdfFontQuery>[];
        for (final query in recentQueries) {
          final key = _queryKey(query);
          if (checkedQueryKeys.add(key)) {
            newQueries.add(query);
          }
        }

        if (newQueries.isNotEmpty) {
          final loadResult = await fm.loadMissingFonts(newQueries);
          for (final u in loadResult.unresolved) {
            unresolvedFaces.add(u.face);
          }
          for (final f in loadResult.failed) {
            unresolvedFaces.add(f.query.face);
          }
          if (loadResult.fontsReloaded) {
            if (usesSharedManager) {
              AppPdfFontManager.instance.notifyExternalFontsLoaded();
            }
            // Reopen only once and re-read ONLY this page; earlier pages are kept.
            await session.sub.cancel();
            await session.doc.dispose();
            session = await openWatched();

            sliceStart = session.discovered.length;
            extracted = await _extractSinglePage(session.doc, pageNumber);
            await Future<void>.delayed(Duration.zero);
          }
        }

        final pageMissingFaces = session.discovered
            .sublist(sliceStart)
            .map((q) => q.face)
            .where(unresolvedFaces.contains)
            .toSet()
            .toList()
          ..sort();

        results.add(
          pageMissingFaces.isEmpty
              ? extracted
              : PdfExtractedPageText(
                  pageNumber: extracted.pageNumber,
                  rawText: extracted.rawText,
                  imageCount: extracted.imageCount,
                  hasTextLayer: extracted.hasTextLayer,
                  unresolvedFonts: List<String>.unmodifiable(pageMissingFaces),
                ),
        );
      }
      return results;
    } finally {
      await session.sub.cancel();
      await session.doc.dispose();
    }
  }

  static String _queryKey(PdfFontQuery q) =>
      '${q.face}|${q.weight}|${q.isItalic}|${q.charset.pdfiumCharsetId}|${q.pitchFamily}';

  Future<PdfExtractedPageText> _extractSinglePage(
    PdfDocument doc,
    int pageNumber,
  ) async {
    if (pageNumber < 1 || pageNumber > doc.pages.length) {
      return PdfExtractedPageText(
        pageNumber: pageNumber,
        rawText: '',
        imageCount: 0,
        hasTextLayer: false,
      );
    }
    final page = doc.pages[pageNumber - 1];
    final raw = await page.loadText();
    final images = await page.loadImages();
    final text = raw?.fullText ?? '';
    return PdfExtractedPageText(
      pageNumber: pageNumber,
      rawText: text,
      imageCount: images.length,
      hasTextLayer: text.trim().isNotEmpty,
    );
  }

  List<PdfOutlineItem> _mapOutline(List<PdfOutlineNode> nodes) {
    return nodes
        .map(
          (node) => PdfOutlineItem(
            title: node.title,
            pageNumber: node.dest?.pageNumber,
            children: _mapOutline(node.children),
          ),
        )
        .toList(growable: false);
  }
}

class _SingleDigestSink implements Sink<Digest> {
  Digest? _digest;

  Digest get digest => _digest!;

  @override
  void add(Digest data) {
    _digest = data;
  }

  @override
  void close() {}
}
