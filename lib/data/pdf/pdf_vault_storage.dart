import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../domain/entities/source.dart';
import '../../domain/markdown/vault_markdown_codec.dart';
import '../../domain/repositories/pdf_document_service.dart';

enum PdfFileAvailability {
  notApplicable,
  available,
  missing,
  checksumMismatch,
}

/// Manages local-first PDF asset paths (`<vault>/assets/pdf/<slug>__<id>.pdf`),
/// streaming atomic copies, and non-destructive integrity verification.
class PdfVaultStorage {
  const PdfVaultStorage();

  static const Uuid _uuid = Uuid();

  /// Resolves the physical PDF file path on disk for [source], or `null` if absent.
  String? resolvePdfFilePath(String vaultRootPath, Source source) {
    final stored = source.pdfPath?.trim();
    if (!source.hasPdf || stored == null || stored.isEmpty) {
      return null;
    }
    return switch (source.pdfStorage!) {
      PdfStorageMode.managed => p.join(vaultRootPath, stored),
      PdfStorageMode.external => stored,
    };
  }

  /// Copies [externalFilePath] via streaming to `<vault>/assets/pdf/<slug>__<id>.pdf`.
  Future<String> copyToManagedStorage({
    required String vaultRootPath,
    required Source source,
    required String externalFilePath,
  }) async {
    final relPath = VaultMarkdownCodec.managedPdfRelativePath(source);
    final targetPath = p.join(vaultRootPath, relPath);
    final dirPath = p.dirname(targetPath);
    await Directory(dirPath).create(recursive: true);

    final tempPath = p.join(
      dirPath,
      '.${p.basename(targetPath)}.tmp.${_uuid.v4()}',
    );
    final tempFile = File(tempPath);
    var renamed = false;

    try {
      final sink = tempFile.openWrite();
      try {
        await sink.addStream(File(externalFilePath).openRead());
        await sink.flush();
      } finally {
        await sink.close();
      }

      const maxAttempts = 5;
      for (var attempt = 0; attempt < maxAttempts; attempt++) {
        try {
          await tempFile.rename(targetPath);
          renamed = true;
          return relPath.replaceAll('\\', '/');
        } on FileSystemException {
          if (attempt == maxAttempts - 1) {
            rethrow;
          }
          await Future<void>.delayed(
            Duration(milliseconds: 20 * (attempt + 1)),
          );
        }
      }
      return relPath.replaceAll('\\', '/');
    } finally {
      if (!renamed && await tempFile.exists()) {
        try {
          await tempFile.delete();
        } on FileSystemException {
          // Best-effort temp cleanup.
        }
      }
    }
  }

  bool existsSync(String vaultRootPath, Source source) {
    final resolved = resolvePdfFilePath(vaultRootPath, source);
    if (resolved == null) {
      return false;
    }
    return File(resolved).existsSync();
  }

  /// Checks file existence first and only verifies SHA-256 asynchronously on demand.
  Future<PdfFileAvailability> verifyIntegrity({
    required String vaultRootPath,
    required Source source,
    required PdfDocumentService pdfService,
  }) async {
    if (!source.hasPdf) {
      return PdfFileAvailability.notApplicable;
    }
    final resolved = resolvePdfFilePath(vaultRootPath, source);
    if (resolved == null || !await File(resolved).exists()) {
      return PdfFileAvailability.missing;
    }
    final expectedSha = source.pdfSha256?.trim();
    if (expectedSha == null || expectedSha.isEmpty) {
      return PdfFileAvailability.available;
    }
    try {
      final actualSha = await pdfService.computeSha256(resolved);
      if (actualSha != expectedSha) {
        return PdfFileAvailability.checksumMismatch;
      }
      return PdfFileAvailability.available;
    } on FileSystemException {
      return PdfFileAvailability.missing;
    }
  }
}
