/// Pure-Dart representation of a PDF outline (bookmark) entry.
class PdfOutlineItem {
  const PdfOutlineItem({
    required this.title,
    this.pageNumber,
    this.children = const [],
  });

  final String title;
  final int? pageNumber;
  final List<PdfOutlineItem> children;
}

/// Summary metadata obtained by inspecting a local PDF file without loading pages into RAM.
class PdfDocumentMetadata {
  const PdfDocumentMetadata({
    required this.filePath,
    required this.fileSizeBytes,
    required this.pageCount,
    required this.sha256,
    this.outline = const [],
  });

  final String filePath;
  final int fileSizeBytes;
  final int pageCount;
  final String sha256;
  final List<PdfOutlineItem> outline;
}

/// Extracted plain text and optional layout signals for a single 1-based PDF page.
class PdfExtractedPageText {
  const PdfExtractedPageText({
    required this.pageNumber,
    required this.rawText,
    this.imageCount,
    this.hasTextLayer,
    this.unresolvedFonts = const [],
  });

  final int pageNumber;
  final String rawText;
  final int? imageCount;
  final bool? hasTextLayer;
  final List<String> unresolvedFonts;
}

/// Pure-Dart PDF inspection & text extraction contract isolating the UI/data
/// PDF engine from domain logic.
abstract interface class PdfDocumentService {
  Future<PdfDocumentMetadata> inspectDocument(String filePath);

  Future<List<PdfOutlineItem>> extractOutline(String filePath);

  Future<PdfExtractedPageText> extractPageText(String filePath, int pageNumber);

  Future<List<PdfExtractedPageText>> extractPageRangeText(
    String filePath, {
    required int startPage,
    required int endPage,
  });

  /// Opens the PDF once and extracts text for all valid [pageNumbers] cleanly.
  Future<List<PdfExtractedPageText>> extractSampledPagesText(
    String filePath,
    List<int> pageNumbers,
  );

  Future<String> computeSha256(String filePath);
}
