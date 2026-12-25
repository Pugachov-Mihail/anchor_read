/// How a PDF attachment is stored relative to the local vault.
enum PdfStorageMode {
  managed('managed'),
  external('external');

  const PdfStorageMode(this.storageKey);
  final String storageKey;

  static PdfStorageMode? fromStorageKey(String? value) {
    if (value == null || value.trim().isEmpty) {
      return null;
    }
    for (final mode in PdfStorageMode.values) {
      if (mode.storageKey == value.trim()) {
        return mode;
      }
    }
    return null;
  }
}

/// Represents an external book, article, PDF document, or pasted text source.
class Source {
  const Source({
    required this.id,
    required this.title,
    this.author,
    required this.createdAt,
    this.pdfStorage,
    this.pdfPath,
    this.pdfSha256,
    this.pdfPageCount,
    this.pdfPageOffset = 0,
  });

  final String id;
  final String title;
  final String? author;
  final DateTime createdAt;
  final PdfStorageMode? pdfStorage;
  final String? pdfPath;
  final String? pdfSha256;
  final int? pdfPageCount;
  final int pdfPageOffset;

  bool get hasPdf => pdfStorage != null && (pdfPath?.trim().isNotEmpty ?? false);

  /// Computes printed book page from 1-based [pdfPage], returning `null`
  /// for front matter pages at or before [pdfPageOffset] (e.g. <= 0).
  int? computePrintedPage(int pdfPage) {
    if (pdfPage <= pdfPageOffset) {
      return null;
    }
    return pdfPage - pdfPageOffset;
  }

  Source copyWith({
    String? id,
    String? title,
    String? author,
    bool clearAuthor = false,
    DateTime? createdAt,
    PdfStorageMode? pdfStorage,
    String? pdfPath,
    String? pdfSha256,
    int? pdfPageCount,
    int? pdfPageOffset,
    bool clearPdf = false,
  }) {
    return Source(
      id: id ?? this.id,
      title: title ?? this.title,
      author: clearAuthor ? null : (author ?? this.author),
      createdAt: createdAt ?? this.createdAt,
      pdfStorage: clearPdf ? null : (pdfStorage ?? this.pdfStorage),
      pdfPath: clearPdf ? null : (pdfPath ?? this.pdfPath),
      pdfSha256: clearPdf ? null : (pdfSha256 ?? this.pdfSha256),
      pdfPageCount: clearPdf ? null : (pdfPageCount ?? this.pdfPageCount),
      pdfPageOffset: clearPdf ? 0 : (pdfPageOffset ?? this.pdfPageOffset),
    );
  }
}
