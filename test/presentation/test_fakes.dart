import 'package:anchor_read/data/pdf/pdf_vault_storage.dart';
import 'package:anchor_read/data/sqlite/sqlite_index_repository.dart';
import 'package:anchor_read/domain/entities/abstraction.dart';
import 'package:anchor_read/domain/entities/capture.dart';
import 'package:anchor_read/domain/entities/chapter.dart';
import 'package:anchor_read/domain/entities/entity_link.dart';
import 'package:anchor_read/domain/entities/reflection.dart';
import 'package:anchor_read/domain/entities/review_card.dart';
import 'package:anchor_read/domain/entities/source.dart';
import 'package:anchor_read/domain/entities/vault_snapshot.dart';
import 'package:anchor_read/domain/markdown/vault_markdown_codec.dart';
import 'package:anchor_read/domain/repositories/pdf_document_service.dart';
import 'package:anchor_read/domain/repositories/settings_repository.dart';
import 'package:anchor_read/domain/repositories/vault_repository.dart';
import 'package:anchor_read/presentation/state/platform_services.dart';
import 'package:anchor_read/presentation/state/providers.dart';
import 'package:anchor_read/presentation/state/vault_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class FakeSettingsRepository implements SettingsRepository {
  FakeSettingsRepository([AppSettings? initial])
      : _settings = initial ?? const AppSettings();

  AppSettings _settings;

  @override
  Future<AppSettings> load() async => _settings;

  @override
  Future<void> save(AppSettings settings) async {
    _settings = settings;
  }
}

class FakePlatformFileService implements PlatformFileService {
  FakePlatformFileService([this.defaultVaultPath = '/memory-vault']);

  final String defaultVaultPath;
  String? nextPickedDirectory;
  ({String name, String content})? nextPickedFile;

  @override
  Future<String> getDefaultVaultPath() async => defaultVaultPath;

  @override
  Future<String?> pickVaultDirectory() async => nextPickedDirectory;

  @override
  Future<({String name, String content})?> pickTextOrMarkdownFile() async =>
      nextPickedFile;

  String? nextPickedPdfPath;

  @override
  Future<String?> pickPdfFile() async => nextPickedPdfPath;
}

/// Pure in-memory [VaultRepository] running synchronously inside `FakeAsync`
/// widget tests while still exercising [VaultMarkdownCodec] round-trips.
class InMemoryVaultRepository implements VaultRepository {
  final Map<String, String> _sourceDocs = {};
  final Map<String, String> _chapterDocs = {};
  final Map<String, String> _abstractionDocs = {};

  @override
  Future<void> ensureStructure() async {}

  @override
  Future<VaultSnapshot> loadAll() async {
    final sources = <Source>[];
    final chapters = <Chapter>[];
    final captures = <Capture>[];
    final abstractions = <Abstraction>[];
    final links = <EntityLink>[];
    final reflections = <Reflection>[];
    final reviewCards = <ReviewCard>[];

    for (final raw in _sourceDocs.values) {
      final parsed = VaultMarkdownCodec.parseSource(raw);
      sources.add(parsed.source);
      links.addAll(parsed.outgoingLinks);
    }
    for (final raw in _chapterDocs.values) {
      final parsed = VaultMarkdownCodec.parseChapter(raw);
      chapters.add(parsed.chapter);
      captures.addAll(parsed.captures);
      links.addAll(parsed.outgoingLinks);
      if (parsed.reflection != null) reflections.add(parsed.reflection!);
      if (parsed.reviewCard != null) reviewCards.add(parsed.reviewCard!);
    }
    for (final raw in _abstractionDocs.values) {
      final parsed = VaultMarkdownCodec.parseAbstraction(raw);
      abstractions.add(parsed.abstraction);
      links.addAll(parsed.outgoingLinks);
      if (parsed.reviewCard != null) reviewCards.add(parsed.reviewCard!);
    }

    return VaultSnapshot(
      sources: sources,
      chapters: chapters,
      captures: captures,
      abstractions: abstractions,
      links: links,
      reflections: reflections,
      reviewCards: reviewCards,
    );
  }

  @override
  Future<void> saveSource(
    Source source, {
    List<EntityLink> outgoingLinks = const [],
  }) async {
    _sourceDocs[source.id] = VaultMarkdownCodec.encodeSource(
      source: source,
      outgoingLinks: outgoingLinks,
    );
  }

  @override
  Future<void> deleteSource(String sourceId) async {
    _sourceDocs.remove(sourceId);
  }

  @override
  Future<void> saveChapter({
    required Chapter chapter,
    required List<Capture> captures,
    required List<EntityLink> outgoingLinks,
    required List<Abstraction> allAbstractions,
    Source? source,
    Reflection? reflection,
    ReviewCard? reviewCard,
  }) async {
    _chapterDocs[chapter.id] = VaultMarkdownCodec.encodeChapter(
      chapter: chapter,
      captures: captures,
      outgoingLinks: outgoingLinks,
      abstractionTitlesById: {
        for (final a in allAbstractions) a.id: a.title,
      },
      source: source,
      reflection: reflection,
      reviewCard: reviewCard,
    );
  }

  @override
  Future<void> deleteChapter(String chapterId) async {
    _chapterDocs.remove(chapterId);
  }

  @override
  Future<void> saveAbstraction({
    required Abstraction abstraction,
    required List<EntityLink> outgoingLinks,
    required List<Abstraction> allAbstractions,
    ReviewCard? reviewCard,
  }) async {
    _abstractionDocs[abstraction.id] = VaultMarkdownCodec.encodeAbstraction(
      abstraction: abstraction,
      outgoingLinks: outgoingLinks,
      targetTitlesById: {
        for (final a in allAbstractions) a.id: a.title,
        abstraction.id: abstraction.title,
      },
      reviewCard: reviewCard,
    );
  }

  @override
  Future<void> deleteAbstraction(String abstractionId) async {
    _abstractionDocs.remove(abstractionId);
  }

  @override
  Future<void> deleteEntitiesWithIdPrefix(String prefix) async {
    _sourceDocs.removeWhere((id, _) => id.startsWith(prefix));
    _chapterDocs.removeWhere((id, _) => id.startsWith(prefix));
    _abstractionDocs.removeWhere((id, _) => id.startsWith(prefix));
  }
}

class FakePdfVaultStorage extends PdfVaultStorage {
  FakePdfVaultStorage([Set<String>? initialExistingPaths])
      : existingPaths = initialExistingPaths ?? <String>{};

  final Set<String> existingPaths;

  @override
  Future<String> copyToManagedStorage({
    required String vaultRootPath,
    required Source source,
    required String externalFilePath,
  }) async {
    final relPath = VaultMarkdownCodec.managedPdfRelativePath(source);
    final resolved = resolvePdfFilePath(
      vaultRootPath,
      source.copyWith(pdfStorage: PdfStorageMode.managed, pdfPath: relPath),
    );
    if (resolved != null) {
      existingPaths.add(resolved);
    }
    return relPath.replaceAll('\\', '/');
  }

  @override
  bool existsSync(String vaultRootPath, Source source) {
    final resolved = resolvePdfFilePath(vaultRootPath, source);
    return resolved != null && existingPaths.contains(resolved);
  }

  @override
  Future<PdfFileAvailability> verifyIntegrity({
    required String vaultRootPath,
    required Source source,
    required PdfDocumentService pdfService,
  }) async {
    if (!source.hasPdf) {
      return PdfFileAvailability.notApplicable;
    }
    final resolved = resolvePdfFilePath(vaultRootPath, source);
    if (resolved == null || !existingPaths.contains(resolved)) {
      return PdfFileAvailability.missing;
    }
    final expectedSha = source.pdfSha256?.trim();
    if (expectedSha == null || expectedSha.isEmpty) {
      return PdfFileAvailability.available;
    }
    final actualSha = await pdfService.computeSha256(resolved);
    return actualSha == expectedSha
        ? PdfFileAvailability.available
        : PdfFileAvailability.checksumMismatch;
  }
}

class FakePdfDocumentService implements PdfDocumentService {
  final Map<String, PdfDocumentMetadata> metadataByPath = {};
  final Map<String, Map<int, PdfExtractedPageText>> pagesByPath = {};
  int inspectCalls = 0;
  int extractSampledCalls = 0;

  @override
  Future<PdfDocumentMetadata> inspectDocument(String filePath) async {
    inspectCalls++;
    return metadataByPath[filePath] ??
        PdfDocumentMetadata(
          filePath: filePath,
          fileSizeBytes: 2048,
          pageCount: 10,
          sha256: 'fake-sha256',
        );
  }

  @override
  Future<List<PdfOutlineItem>> extractOutline(String filePath) async {
    return (await inspectDocument(filePath)).outline;
  }

  @override
  Future<PdfExtractedPageText> extractPageText(
    String filePath,
    int pageNumber,
  ) async {
    final fromMap = pagesByPath[filePath]?[pageNumber];
    if (fromMap != null) return fromMap;
    return PdfExtractedPageText(
      pageNumber: pageNumber,
      rawText: 'Текст тестовой страницы $pageNumber достаточно длинный для анализа.',
      imageCount: 0,
      hasTextLayer: true,
    );
  }

  @override
  Future<List<PdfExtractedPageText>> extractPageRangeText(
    String filePath, {
    required int startPage,
    required int endPage,
  }) async {
    final out = <PdfExtractedPageText>[];
    for (var p = startPage; p <= endPage; p++) {
      out.add(await extractPageText(filePath, p));
    }
    return out;
  }

  @override
  Future<List<PdfExtractedPageText>> extractSampledPagesText(
    String filePath,
    List<int> pageNumbers,
  ) async {
    extractSampledCalls++;
    final out = <PdfExtractedPageText>[];
    for (final p in pageNumbers) {
      out.add(await extractPageText(filePath, p));
    }
    return out;
  }

  @override
  Future<String> computeSha256(String filePath) async {
    return (await inspectDocument(filePath)).sha256;
  }
}

({
  List<Override> overrides,
  FakeSettingsRepository settingsRepo,
  FakePlatformFileService fileService,
  FakePdfDocumentService pdfService,
  FakePdfVaultStorage? fakePdfStorage,
  VaultRepository vault,
  SqliteIndexRepository index,
  VaultController controller,
}) buildTestOverrides({
  AppSettings? initialSettings,
  FakePdfDocumentService? pdfService,
  PdfVaultStorage? pdfVaultStorage,
  PdfViewerWidgetBuilder? pdfViewerFactory,
  VaultRepository? vaultOverride,
  String? vaultPathOverride,
}) {
  final vaultPath = vaultPathOverride ?? '/memory-vault';
  final settingsRepo = FakeSettingsRepository(
    (initialSettings ?? const AppSettings()).copyWith(vaultPath: vaultPath),
  );
  final fileService = FakePlatformFileService(vaultPath);
  final fakePdfService = pdfService ?? FakePdfDocumentService();
  final storage = pdfVaultStorage ?? FakePdfVaultStorage();
  final vault = vaultOverride ?? InMemoryVaultRepository();
  final index = SqliteIndexRepository(inMemory: true);
  final controller = VaultController(
    settingsRepository: settingsRepo,
    fileService: fileService,
    pdfService: fakePdfService,
    pdfVaultStorage: storage,
    storageFactory: (_) => (vault: vault, index: index),
  );

  return (
    overrides: [
      settingsRepositoryProvider.overrideWithValue(settingsRepo),
      platformFileServiceProvider.overrideWithValue(fileService),
      pdfDocumentServiceProvider.overrideWithValue(fakePdfService),
      if (pdfViewerFactory != null)
        pdfViewerFactoryProvider.overrideWithValue(pdfViewerFactory),
      vaultControllerProvider.overrideWith((ref) {
        controller.initialize();
        return controller;
      }),
    ],
    settingsRepo: settingsRepo,
    fileService: fileService,
    pdfService: fakePdfService,
    fakePdfStorage: storage is FakePdfVaultStorage ? storage : null,
    vault: vault,
    index: index,
    controller: controller,
  );
}
