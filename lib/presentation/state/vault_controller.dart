import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../data/file_vault/seed_data_service.dart';
import '../../data/file_vault/vault_file_repository.dart';
import '../../data/pdf/pdf_vault_storage.dart';
import '../../data/pdf/pdfrx_document_service.dart';
import '../../data/sqlite/sqlite_index_repository.dart';
import '../../domain/entities/abstraction.dart';
import '../../domain/entities/capture.dart';
import '../../domain/entities/chapter.dart';
import '../../domain/entities/entity_link.dart';
import '../../domain/entities/reflection.dart';
import '../../domain/entities/review_card.dart';
import '../../domain/entities/source.dart';
import '../../domain/heuristics/copy_paste_detector.dart';
import '../../domain/heuristics/jargon_check.dart';
import '../../domain/heuristics/maturity_evaluator.dart';
import '../../domain/heuristics/related_abstractions_ranker.dart';
import '../../domain/heuristics/sm2_scheduler.dart';
import '../../domain/heuristics/wip_limit_policy.dart';
import '../../domain/pdf/pdf_text_cleanup.dart';
import '../../domain/repositories/index_repository.dart';
import '../../domain/repositories/pdf_document_service.dart';
import '../../domain/repositories/semantic_searcher.dart';
import '../../domain/repositories/settings_repository.dart';
import '../../domain/repositories/vault_repository.dart';
import '../../domain/services/anchor_read_engine.dart';
import 'platform_services.dart';
import 'vault_state.dart';

/// Factory creating storage repositories for a resolved vault folder path.
typedef VaultStorageFactory = ({
  VaultRepository vault,
  IndexRepository index,
}) Function(String vaultPath);

/// Main application coordinator connecting Markdown vault, SQLite FTS5 index,
/// pure-Dart heuristics, and adaptive UI screens.
class VaultController extends StateNotifier<VaultUiState> {
  VaultController({
    required this._settingsRepository,
    required this._fileService,
    VaultStorageFactory? storageFactory,
    this._engine = const AnchorReadEngine(),
    this._wipPolicy = const WipLimitPolicy(),
    this._ranker = const RelatedAbstractionsRanker(),
    this._semanticSearcher = const NoOpSemanticSearcher(),
    this._seedService = const SeedDataService(),
    this._pdfService = const PdfrxDocumentService(),
    this._pdfVaultStorage = const PdfVaultStorage(),
    this._seedInitialDemo = true,
  })  : _storageFactory = storageFactory ?? _defaultStorageFactory,
        super(const VaultUiState());

  final SettingsRepository _settingsRepository;
  final PlatformFileService _fileService;
  final VaultStorageFactory _storageFactory;
  final AnchorReadEngine _engine;
  final WipLimitPolicy _wipPolicy;
  final RelatedAbstractionsRanker _ranker;
  final SemanticSearcher _semanticSearcher;
  final SeedDataService _seedService;
  final PdfDocumentService _pdfService;
  final PdfVaultStorage _pdfVaultStorage;
  final bool _seedInitialDemo;

  final Set<String> _shaCheckedSourceKeys = <String>{};

  static const Uuid _uuid = Uuid();

  VaultRepository? _vault;
  IndexRepository? _index;

  static ({VaultRepository vault, IndexRepository index}) _defaultStorageFactory(
    String vaultPath,
  ) {
    return (
      vault: VaultFileRepository(vaultPath),
      index: SqliteIndexRepository(
        dbPath: p.join(vaultPath, '.anchor_read_index.sqlite'),
      ),
    );
  }

  Future<void> initialize() async {
    state = state.copyWith(isLoading: true, clearStatusBanner: true);
    final settings = await _settingsRepository.load();
    final resolvedPath = settings.vaultPath?.isNotEmpty == true
        ? settings.vaultPath!
        : await _fileService.getDefaultVaultPath();

    await _openVaultAt(
      resolvedPath,
      settings.copyWith(vaultPath: resolvedPath),
    );
  }

  Future<void> _openVaultAt(String vaultPath, AppSettings settings) async {
    await _index?.close();
    _shaCheckedSourceKeys.clear();
    final bundle = _storageFactory(vaultPath);
    _vault = bundle.vault;
    _index = bundle.index;

    await _vault!.ensureStructure();
    await _index!.initialize();

    if (_seedInitialDemo) {
      await _seedService.seedIfEmpty(_vault!);
    }

    final snapshot = await _vault!.loadAll();
    await _index!.rebuildFromVault(snapshot);
    await _settingsRepository.save(settings);
    await _refreshStateFromIndex(
      vaultPath: vaultPath,
      settings: settings,
      loadWarnings: snapshot.warnings,
    );
  }

  Future<void> _refreshStateFromIndex({
    String? vaultPath,
    AppSettings? settings,
    String? statusBanner,
    bool clearStatusBanner = false,
    List<String>? loadWarnings,
  }) async {
    final idx = _index!;
    final effectiveSettings = settings ?? state.settings;
    final sources = await idx.listSources();
    final chapters = await idx.listChapters();
    final captures = await idx.listCaptures();
    final abstractions = await idx.listAbstractions();
    final links = await idx.listLinks();
    final reflections = await idx.listReflections();
    final reviewCards = await idx.listReviewCards();

    final wip = _wipPolicy.evaluate(
      allCaptures: captures,
      wipLimit: effectiveSettings.inboxWipLimit,
    );

    final selectedSourceId =
        sources.any((s) => s.id == state.selectedSourceId)
            ? state.selectedSourceId
            : (sources.isEmpty ? null : sources.first.id);

    final selectedChapterId =
        chapters.any((c) => c.id == state.selectedChapterId)
            ? state.selectedChapterId
            : (chapters.isEmpty ? null : chapters.first.id);

    final selectedAbstractionId =
        abstractions.any((a) => a.id == state.selectedAbstractionId)
            ? state.selectedAbstractionId
            : (abstractions.isEmpty ? null : abstractions.first.id);

    final effectiveVaultPath = vaultPath ?? state.vaultPath;
    final availabilityMap = _quickPdfAvailabilityMap(
      effectiveVaultPath,
      sources,
    );

    state = state.copyWith(
      isLoading: false,
      vaultPath: effectiveVaultPath,
      settings: effectiveSettings,
      sources: sources,
      chapters: chapters,
      captures: captures,
      abstractions: abstractions,
      links: links,
      reflections: reflections,
      reviewCards: reviewCards,
      selectedSourceId: selectedSourceId,
      selectedChapterId: selectedChapterId,
      selectedAbstractionId: selectedAbstractionId,
      wipStatus: wip,
      pdfAvailabilityBySourceId: availabilityMap,
      loadWarnings: loadWarnings,
      statusBanner: statusBanner,
      clearStatusBanner: clearStatusBanner,
    );
  }

  Map<String, PdfFileAvailability> _quickPdfAvailabilityMap(
    String vaultPath,
    List<Source> sources,
  ) {
    final result = <String, PdfFileAvailability>{};
    for (final src in sources) {
      if (!src.hasPdf) {
        result[src.id] = PdfFileAvailability.notApplicable;
        continue;
      }
      final exists = _pdfVaultStorage.existsSync(vaultPath, src);
      if (!exists) {
        result[src.id] = PdfFileAvailability.missing;
      } else {
        final previous = state.pdfAvailabilityBySourceId[src.id];
        result[src.id] = previous == PdfFileAvailability.checksumMismatch
            ? PdfFileAvailability.checksumMismatch
            : PdfFileAvailability.available;
      }
    }
    return result;
  }

  String? resolvePdfFilePath(Source source) {
    if (state.vaultPath.isEmpty) {
      return null;
    }
    return _pdfVaultStorage.resolvePdfFilePath(state.vaultPath, source);
  }

  Future<void> verifyPdfSourceIntegrity(String sourceId) async {
    final source = state.sources.where((s) => s.id == sourceId).firstOrNull;
    if (source == null || !source.hasPdf || state.vaultPath.isEmpty) {
      return;
    }
    final checkKey = '${source.id}:${source.pdfPath}:${source.pdfSha256}';
    final status = await _pdfVaultStorage.verifyIntegrity(
      vaultRootPath: state.vaultPath,
      source: source,
      pdfService: _pdfService,
    );
    if (!mounted) return;
    _shaCheckedSourceKeys.add(checkKey);
    final updated = Map<String, PdfFileAvailability>.from(
      state.pdfAvailabilityBySourceId,
    )..[sourceId] = status;
    state = state.copyWith(pdfAvailabilityBySourceId: updated);
  }

  void ensurePdfIntegrityCheckedInBackground(Source? source) {
    if (source == null || !source.hasPdf) {
      return;
    }
    final checkKey = '${source.id}:${source.pdfPath}:${source.pdfSha256}';
    if (_shaCheckedSourceKeys.contains(checkKey)) {
      return;
    }
    _shaCheckedSourceKeys.add(checkKey);
    verifyPdfSourceIntegrity(source.id);
  }

  void requestJumpToPdfPage({
    required String chapterId,
    required int pageNumber,
  }) {
    Chapter? found;
    for (final ch in state.chapters) {
      if (ch.id == chapterId) {
        found = ch;
        break;
      }
    }
    state = state.copyWith(
      selectedChapterId: chapterId,
      selectedSourceId: found?.sourceId ?? state.selectedSourceId,
      requestedPdfJump: (chapterId: chapterId, pageNumber: pageNumber),
    );
  }

  void consumeRequestedPdfJump() {
    if (state.requestedPdfJump != null) {
      state = state.copyWith(clearRequestedPdfJump: true);
    }
  }

  void selectSource(String sourceId) {
    final matchingChapters = state.chapters
        .where((c) => c.sourceId == sourceId)
        .toList(growable: false);
    state = state.copyWith(
      selectedSourceId: sourceId,
      selectedChapterId: matchingChapters.isNotEmpty
          ? matchingChapters.first.id
          : state.selectedChapterId,
    );
  }

  void selectChapter(String chapterId) {
    Chapter? found;
    for (final ch in state.chapters) {
      if (ch.id == chapterId) {
        found = ch;
        break;
      }
    }
    state = state.copyWith(
      selectedChapterId: chapterId,
      selectedSourceId: found?.sourceId ?? state.selectedSourceId,
    );
  }

  void selectAbstraction(String abstractionId) {
    state = state.copyWith(selectedAbstractionId: abstractionId);
  }

  Future<Source> createSource({
    required String title,
    String? author,
  }) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      throw const DomainValidationException('Введите название источника.');
    }
    final source = Source(
      id: 'src-${_shortUuid()}',
      title: trimmed,
      author: author?.trim().isEmpty == true ? null : author?.trim(),
      createdAt: DateTime.now().toUtc(),
    );
    await _vault!.saveSource(source);
    await _index!.upsertSource(source);
    state = state.copyWith(selectedSourceId: source.id);
    await _refreshStateFromIndex(clearStatusBanner: true);
    return source;
  }

  Future<Chapter> createChapter({
    required String sourceId,
    required String title,
    required String body,
    required String preQuestion,
    String? preGuess,
    required int confidenceBefore,
    ChapterContentMode contentMode = ChapterContentMode.markdown,
    int? pageStart,
    int? pageEnd,
  }) async {
    final source = state.sources.firstWhere((s) => s.id == sourceId);
    final chapter = _engine.createChapterContract(
      id: 'ch-${_shortUuid()}',
      sourceId: source.id,
      sourceTitle: source.title,
      title: title,
      body: body,
      preQuestion: preQuestion,
      preGuess: preGuess,
      confidenceBefore: confidenceBefore,
      now: DateTime.now().toUtc(),
      contentMode: contentMode,
      pageStart: pageStart,
      pageEnd: pageEnd,
    );
    await _vault!.saveChapter(
      chapter: chapter,
      captures: const [],
      outgoingLinks: const [],
      allAbstractions: state.abstractions,
      source: source,
    );
    await _index!.upsertChapterBundle(
      chapter: chapter,
      captures: const [],
      outgoingLinks: const [],
    );
    state = state.copyWith(
      selectedSourceId: source.id,
      selectedChapterId: chapter.id,
    );
    await _refreshStateFromIndex(clearStatusBanner: true);
    return chapter;
  }

  Future<Source> importPdfSource({
    required String title,
    String? author,
    required String pickedFilePath,
    required PdfStorageMode storageMode,
    required int pdfPageOffset,
    required PdfDocumentMetadata metadata,
    List<
        ({
          String title,
          int pageStart,
          int pageEnd,
          String preQuestion,
          String? preGuess,
          int confidenceBefore,
        })> chapters = const [],
    bool allowDeferredQuestions = false,
  }) async {
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      throw const DomainValidationException('Введите название источника.');
    }
    final now = DateTime.now().toUtc();
    final srcId = 'src-${_shortUuid()}';
    var source = Source(
      id: srcId,
      title: trimmedTitle,
      author: author?.trim().isEmpty == true ? null : author?.trim(),
      createdAt: now,
      pdfStorage: storageMode,
      pdfPath: pickedFilePath,
      pdfSha256: metadata.sha256,
      pdfPageCount: metadata.pageCount,
      pdfPageOffset: pdfPageOffset,
    );

    if (storageMode == PdfStorageMode.managed) {
      final managedRelPath = await _pdfVaultStorage.copyToManagedStorage(
        vaultRootPath: state.vaultPath,
        source: source,
        externalFilePath: pickedFilePath,
      );
      source = source.copyWith(pdfPath: managedRelPath);
    }

    await _vault!.saveSource(source);
    await _index!.upsertSource(source);

    final createdChapters = <Chapter>[];
    final canDefer = allowDeferredQuestions && chapters.length > 1;
    for (final draft in chapters) {
      final chapter = _engine.createPdfBatchChapter(
        id: 'ch-${_shortUuid()}',
        sourceId: source.id,
        sourceTitle: source.title,
        title: draft.title,
        pageStart: draft.pageStart,
        pageEnd: draft.pageEnd,
        preQuestion: draft.preQuestion,
        allowDeferredPreQuestion: canDefer,
        preGuess: draft.preGuess,
        confidenceBefore: draft.confidenceBefore,
        now: now,
      );
      await _vault!.saveChapter(
        chapter: chapter,
        captures: const [],
        outgoingLinks: const [],
        allAbstractions: state.abstractions,
        source: source,
      );
      await _index!.upsertChapterBundle(
        chapter: chapter,
        captures: const [],
        outgoingLinks: const [],
      );
      createdChapters.add(chapter);
    }

    state = state.copyWith(
      selectedSourceId: source.id,
      selectedChapterId:
          createdChapters.isNotEmpty ? createdChapters.first.id : null,
    );
    await _refreshStateFromIndex(
      statusBanner:
          'Импортирован PDF «${source.title}» (глав: ${createdChapters.length}).',
    );
    return source;
  }

  Future<void> updateChapterContract({
    required String chapterId,
    required String preQuestion,
    String? preGuess,
    required int confidenceBefore,
  }) async {
    final trimmedQ = preQuestion.trim();
    if (trimmedQ.isEmpty) {
      throw const DomainValidationException(
        'Задайте вопрос контракта главы до начала чтения.',
      );
    }
    final chapter = state.chapters.firstWhere((c) => c.id == chapterId);
    final updated = chapter.copyWith(
      preQuestion: trimmedQ,
      preGuess: preGuess?.trim().isEmpty == true ? null : preGuess?.trim(),
      clearPreGuess: preGuess?.trim().isEmpty == true,
      confidenceBefore: confidenceBefore.clamp(1, 5),
      updatedAt: DateTime.now().toUtc(),
    );
    await _persistChapterBundle(updated);
    await _refreshStateFromIndex(
      statusBanner: 'Контракт главы обновлён.',
    );
  }

  Future<void> relinkSourcePdf({
    required String sourceId,
    required String newFilePath,
  }) async {
    final source = state.sources.firstWhere((s) => s.id == sourceId);
    final meta = await _pdfService.inspectDocument(newFilePath);
    var updated = source.copyWith(
      pdfSha256: meta.sha256,
      pdfPageCount: meta.pageCount,
    );
    if (source.pdfStorage == PdfStorageMode.managed) {
      final relPath = await _pdfVaultStorage.copyToManagedStorage(
        vaultRootPath: state.vaultPath,
        source: updated,
        externalFilePath: newFilePath,
      );
      updated = updated.copyWith(pdfPath: relPath);
    } else {
      updated = updated.copyWith(
        pdfStorage: PdfStorageMode.external,
        pdfPath: newFilePath,
      );
    }
    await _vault!.saveSource(updated);
    await _index!.upsertSource(updated);
    _shaCheckedSourceKeys.removeWhere((k) => k.startsWith('${source.id}:'));
    final updatedAvailability = Map<String, PdfFileAvailability>.from(
      state.pdfAvailabilityBySourceId,
    )..[source.id] = PdfFileAvailability.available;
    state = state.copyWith(pdfAvailabilityBySourceId: updatedAvailability);
    await _refreshStateFromIndex(
      statusBanner: 'PDF перепривязан, все главы и зацепки сохранены.',
    );
  }

  Future<void> acceptChangedPdfChecksum(String sourceId) async {
    final source = state.sources.firstWhere((s) => s.id == sourceId);
    final resolved = resolvePdfFilePath(source);
    if (resolved == null ||
        !_pdfVaultStorage.existsSync(state.vaultPath, source)) {
      return;
    }
    final meta = await _pdfService.inspectDocument(resolved);
    final updated = source.copyWith(
      pdfSha256: meta.sha256,
      pdfPageCount: meta.pageCount,
    );
    await _vault!.saveSource(updated);
    await _index!.upsertSource(updated);
    _shaCheckedSourceKeys.removeWhere((k) => k.startsWith('${source.id}:'));
    final updatedAvailability = Map<String, PdfFileAvailability>.from(
      state.pdfAvailabilityBySourceId,
    )..[source.id] = PdfFileAvailability.available;
    state = state.copyWith(pdfAvailabilityBySourceId: updatedAvailability);
    await _refreshStateFromIndex(
      statusBanner: 'Контрольная сумма PDF обновлена.',
    );
  }

  Future<Chapter> extractPdfChapterToMarkdown({
    required String chapterId,
    bool mergeHyphenations = true,
  }) async {
    final chapter = state.chapters.firstWhere((c) => c.id == chapterId);
    final source = state.sources.firstWhere((s) => s.id == chapter.sourceId);
    final pdfPath = resolvePdfFilePath(source);
    if (pdfPath == null ||
        !_pdfVaultStorage.existsSync(state.vaultPath, source)) {
      throw const DomainValidationException('PDF-файл недоступен на диске.');
    }
    final start = chapter.pageStart ?? 1;
    final end = chapter.pageEnd ?? source.pdfPageCount ?? start;
    final pages = await _pdfService.extractPageRangeText(
      pdfPath,
      startPage: start,
      endPage: end,
    );
    const cleanup = PdfTextCleanup();
    final bodyBuffer = StringBuffer();
    for (final page in pages) {
      final printed = source.computePrintedPage(page.pageNumber);
      final pageHeader = printed != null
          ? '<!-- стр. ${page.pageNumber} (кн. $printed) -->'
          : '<!-- стр. ${page.pageNumber} -->';
      final cleaned = cleanup.clean(
        page.rawText,
        mergeHyphenations: mergeHyphenations,
      );
      if (bodyBuffer.isNotEmpty) {
        bodyBuffer.writeln();
      }
      bodyBuffer
        ..writeln(pageHeader)
        ..writeln(cleaned.cleanedText);
    }

    final question = chapter.preQuestion.trim().isNotEmpty
        ? chapter.preQuestion.trim()
        : 'Какова главная идея извлечённого фрагмента (${chapter.title})?';

    final mdChapter = await createChapter(
      sourceId: source.id,
      title: '${chapter.title} (MD)',
      body: bodyBuffer.toString().trimRight(),
      preQuestion: question,
      preGuess: chapter.preGuess,
      confidenceBefore: chapter.confidenceBefore,
      contentMode: ChapterContentMode.markdown,
    );
    return mdChapter;
  }

  Future<String?> pickPdfFilePath() => _fileService.pickPdfFile();

  Future<PdfDocumentMetadata> inspectPdfFile(String filePath) =>
      _pdfService.inspectDocument(filePath);

  Future<PdfExtractedPageText> extractPdfPageText(
    String filePath,
    int pageNumber,
  ) =>
      _pdfService.extractPageText(filePath, pageNumber);

  Future<List<PdfExtractedPageText>> extractSampledPdfPages(
    String filePath,
    List<int> pageNumbers,
  ) =>
      _pdfService.extractSampledPagesText(filePath, pageNumbers);

  Future<void> updateChapterText({
    required String chapterId,
    required String newBody,
  }) async {
    final chapter = state.chapters.firstWhere((c) => c.id == chapterId);
    final updated = chapter.copyWith(
      body: newBody,
      updatedAt: DateTime.now().toUtc(),
    );
    await _persistChapterBundle(updated);
    await _refreshStateFromIndex(clearStatusBanner: true);
  }

  Future<CaptureAttemptOutcome> addCapture({
    required String chapterId,
    required CaptureKind kind,
    required String text,
    required String marginCue,
    String? abstractionId,
    LinkRelation relation = LinkRelation.supports,
    String? whyNote,
    String? antiAnalogy,
    int? pageNumber,
    int? printedPage,
    bool bypassWipLimit = false,
  }) async {
    final chapter = state.chapters.firstWhere((c) => c.id == chapterId);
    _engine.ensureChapterHasContract(chapter);
    final source = state.sources.where((s) => s.id == chapter.sourceId).firstOrNull;
    final resolvedPrintedPage = printedPage ??
        (pageNumber != null ? source?.computePrintedPage(pageNumber) : null);

    final currentWip = _wipPolicy.evaluate(
      allCaptures: state.captures,
      wipLimit: state.settings.inboxWipLimit,
    );
    if (!bypassWipLimit &&
        abstractionId == null &&
        currentWip.isLimitReached) {
      return CaptureAttemptOutcome(
        wipLimitTriggered: true,
        wipStatus: currentWip,
      );
    }

    final now = DateTime.now().toUtc();
    final capture = _engine.createCapture(
      id: 'cap-${_shortUuid()}',
      chapterId: chapterId,
      kind: kind,
      text: text,
      marginCue: marginCue,
      abstractionId: abstractionId,
      pageNumber: pageNumber,
      printedPage: resolvedPrintedPage,
      chapterPreQuestion: chapter.preQuestion,
      now: now,
    );

    EntityLink? newLink;
    if (abstractionId != null) {
      newLink = _engine.createLink(
        id: 'lnk-${_shortUuid()}',
        fromType: LinkEndpointType.capture,
        fromId: capture.id,
        toType: LinkEndpointType.abstraction,
        toId: abstractionId,
        relation: relation,
        whyNote: whyNote,
        antiAnalogy: antiAnalogy,
        now: now,
      );
    }

    final existingCaptures = _capturesForChapter(chapterId);
    final existingLinks = _outgoingLinksForChapter(chapterId);

    await _persistChapterBundle(
      chapter.copyWith(updatedAt: now),
      capturesOverride: [capture, ...existingCaptures],
      linksOverride: [
        if (newLink != null) newLink,
        ...existingLinks,
      ],
    );

    if (abstractionId != null) {
      await _recomputeAbstractionMaturities({abstractionId});
    }
    await _refreshStateFromIndex(clearStatusBanner: true);

    return CaptureAttemptOutcome(savedCapture: capture);
  }

  Future<void> dropCapture(String captureId) async {
    final capture = state.captures.firstWhere((c) => c.id == captureId);
    final updatedCapture = capture.copyWith(
      status: CaptureStatus.dropped,
      clearAbstractionId: true,
    );
    final chapter = state.chapters.firstWhere((c) => c.id == capture.chapterId);
    final chapterCaptures = _capturesForChapter(chapter.id)
        .map((c) => c.id == captureId ? updatedCapture : c)
        .toList(growable: false);
    final chapterLinks = _outgoingLinksForChapter(chapter.id)
        .where(
          (l) => !(l.fromType == LinkEndpointType.capture &&
              l.fromId == captureId),
        )
        .toList(growable: false);

    await _persistChapterBundle(
      chapter.copyWith(updatedAt: DateTime.now().toUtc()),
      capturesOverride: chapterCaptures,
      linksOverride: chapterLinks,
    );
    await _refreshStateFromIndex(clearStatusBanner: true);
  }

  Future<Abstraction> assembleAbstractionFromCaptures({
    required String title,
    required String plainSummary,
    required String boundaries,
    required List<String> captureIds,
    required Map<String, LinkRelation> relationsByCaptureId,
    Map<String, String?> antiAnalogiesByCaptureId = const {},
    Map<String, String?> whyNotesByCaptureId = const {},
  }) async {
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      throw const DomainValidationException('Введите название абстракции.');
    }
    if (captureIds.isEmpty) {
      throw const DomainValidationException(
        'Выберите хотя бы одну зацепку из инбокса.',
      );
    }

    final now = DateTime.now().toUtc();
    final absId = 'abs-${_shortUuid()}';

    // Validate all link constraints before mutating storage.
    final createdLinksByChapter = <String, List<EntityLink>>{};
    final updatedCapturesByChapter = <String, List<Capture>>{};
    for (final capId in captureIds) {
      final cap = state.captures.firstWhere((c) => c.id == capId);
      final rel = relationsByCaptureId[capId] ?? LinkRelation.supports;
      final link = _engine.createLink(
        id: 'lnk-${_shortUuid()}',
        fromType: LinkEndpointType.capture,
        fromId: cap.id,
        toType: LinkEndpointType.abstraction,
        toId: absId,
        relation: rel,
        whyNote: whyNotesByCaptureId[capId],
        antiAnalogy: antiAnalogiesByCaptureId[capId],
        now: now,
      );
      createdLinksByChapter.putIfAbsent(cap.chapterId, () => []).add(link);
      updatedCapturesByChapter
          .putIfAbsent(cap.chapterId, () => [])
          .add(
            cap.copyWith(
              status: CaptureStatus.distilled,
              abstractionId: absId,
            ),
          );
    }

    final abstraction = Abstraction(
      id: absId,
      title: trimmedTitle,
      plainSummary: plainSummary.trim(),
      boundaries: boundaries.trim(),
      maturity: AbstractionMaturity.seed,
      createdAt: now,
      updatedAt: now,
    );

    final reviewCard = ReviewCard(
      id: 'rev-abs-$absId',
      targetType: ReviewTargetType.abstraction,
      targetId: absId,
      promptType: ReviewPromptType.abstractionExplain,
      nextDueAt: DateTime(now.year, now.month, now.day).add(
        const Duration(days: 1),
      ),
      intervalDays: 1,
      easeFactor: Sm2Scheduler.defaultEaseFactor,
      repetitions: 0,
    );

    final allAbstractions = [...state.abstractions, abstraction];
    await _vault!.saveAbstraction(
      abstraction: abstraction,
      outgoingLinks: const [],
      allAbstractions: allAbstractions,
      reviewCard: reviewCard,
    );
    await _index!.upsertAbstractionBundle(
      abstraction: abstraction,
      outgoingLinks: const [],
      reviewCard: reviewCard,
    );

    for (final entry in updatedCapturesByChapter.entries) {
      final chapter = state.chapters.firstWhere((c) => c.id == entry.key);
      final replacedMap = {for (final c in entry.value) c.id: c};
      final nextCaptures = _capturesForChapter(chapter.id)
          .map((c) => replacedMap[c.id] ?? c)
          .toList(growable: false);
      final nextLinks = [
        ..._outgoingLinksForChapter(chapter.id),
        ...?createdLinksByChapter[chapter.id],
      ];
      await _persistChapterBundle(
        chapter.copyWith(updatedAt: now),
        capturesOverride: nextCaptures,
        linksOverride: nextLinks,
        allAbstractionsOverride: allAbstractions,
      );
    }

    await _recomputeAbstractionMaturities({absId});
    state = state.copyWith(selectedAbstractionId: absId);
    await _refreshStateFromIndex(clearStatusBanner: true);
    return state.abstractions.firstWhere((a) => a.id == absId);
  }

  Future<void> linkCaptureToAbstraction({
    required String captureId,
    required String abstractionId,
    required LinkRelation relation,
    String? whyNote,
    String? antiAnalogy,
  }) async {
    final now = DateTime.now().toUtc();
    final cap = state.captures.firstWhere((c) => c.id == captureId);
    final link = _engine.createLink(
      id: 'lnk-${_shortUuid()}',
      fromType: LinkEndpointType.capture,
      fromId: cap.id,
      toType: LinkEndpointType.abstraction,
      toId: abstractionId,
      relation: relation,
      whyNote: whyNote,
      antiAnalogy: antiAnalogy,
      now: now,
    );

    final updatedCap = cap.copyWith(
      status: CaptureStatus.distilled,
      abstractionId: abstractionId,
    );
    final chapter = state.chapters.firstWhere((c) => c.id == cap.chapterId);
    final nextCaptures = _capturesForChapter(chapter.id)
        .map((c) => c.id == captureId ? updatedCap : c)
        .toList(growable: false);
    final nextLinks = [
      ..._outgoingLinksForChapter(chapter.id).where(
        (l) => !(l.fromType == LinkEndpointType.capture &&
            l.fromId == captureId &&
            l.toId == abstractionId),
      ),
      link,
    ];

    await _persistChapterBundle(
      chapter.copyWith(updatedAt: now),
      capturesOverride: nextCaptures,
      linksOverride: nextLinks,
    );
    await _recomputeAbstractionMaturities({abstractionId});
    await _refreshStateFromIndex(clearStatusBanner: true);
  }

  Future<BlindClosureOutcome> submitBlindClosure({
    required String chapterId,
    required String userText,
    required SurpriseLevel surpriseLevel,
    required String openQuestion,
  }) async {
    final now = DateTime.now().toUtc();
    final chapter = state.chapters.firstWhere((c) => c.id == chapterId);
    final captures = _capturesForChapter(chapterId);
    final existingReflection = _reflectionForChapter(chapterId);
    final existingCard = _reviewCardForTarget(
      ReviewTargetType.chapter,
      chapterId,
    );

    final outcome = _engine.completeBlindClosure(
      chapter: chapter,
      chapterCaptures: captures,
      reflectionId: existingReflection?.id ?? 'refl-${_shortUuid()}',
      userText: userText,
      surpriseLevel: surpriseLevel,
      openQuestion: openQuestion,
      copyPasteThreshold: state.settings.copyPasteThreshold,
      now: now,
      existingReviewCard: existingCard,
    );

    await _persistChapterBundle(
      outcome.chapter,
      capturesOverride: captures,
      linksOverride: _outgoingLinksForChapter(chapterId),
      reflectionOverride: outcome.reflection,
      reviewCardOverride: outcome.reviewCard,
    );

    final touchedAbsIds = _linkedAbstractionIdsForChapter(chapterId);
    await _recomputeAbstractionMaturities(touchedAbsIds);
    await _refreshStateFromIndex(clearStatusBanner: true);

    final suggestions = await suggestRelatedAbstractions(chapterId);
    return BlindClosureOutcome(
      chapter: outcome.chapter,
      reflection: outcome.reflection,
      copyPasteResult: outcome.copyPasteResult,
      jargonResult: outcome.jargonResult,
      suggestions: suggestions,
    );
  }

  Future<({CopyPasteResult copyPaste, JargonCheckResult jargon})> updateSelfCheck({
    required String chapterId,
    required bool hasOwnExample,
    required String exampleNote,
    required bool preservedConstraints,
    required String boundaryNote,
    required bool explainableWithoutJargon,
    required String openQuestion,
  }) async {
    final now = DateTime.now().toUtc();
    final chapter = state.chapters.firstWhere((c) => c.id == chapterId);
    final captures = _capturesForChapter(chapterId);
    final currentReflection = _reflectionForChapter(chapterId);
    if (currentReflection == null) {
      throw const DomainValidationException('Сначала сохраните вывод главы.');
    }

    final updatedReflection = currentReflection.copyWith(
      hasOwnExample: hasOwnExample,
      exampleNote: exampleNote.trim(),
      preservedConstraints: preservedConstraints,
      boundaryNote: boundaryNote.trim(),
      explainableWithoutJargon: explainableWithoutJargon,
      openQuestion: openQuestion.trim(),
    );

    final copyPaste = const CopyPasteDetector().analyze(
      reflectionText: updatedReflection.userText,
      captures: captures,
      threshold: state.settings.copyPasteThreshold,
    );
    final sourceChapterIds = state.chapters
        .where((c) => c.sourceId == chapter.sourceId)
        .map((c) => c.id)
        .toSet();
    final chapterAndSourceCaptures = state.captures
        .where((c) => sourceChapterIds.contains(c.chapterId))
        .toList(growable: false);
    final jargon = const JargonCheck().evaluate(
      reflection: updatedReflection,
      chapterAndSourceCaptures: chapterAndSourceCaptures,
    );

    await _persistChapterBundle(
      chapter.copyWith(updatedAt: now),
      reflectionOverride: updatedReflection,
    );
    await _recomputeAbstractionMaturities(
      _linkedAbstractionIdsForChapter(chapterId),
    );
    await _refreshStateFromIndex(clearStatusBanner: true);

    return (copyPaste: copyPaste, jargon: jargon);
  }

  Future<void> addEntityLink({
    required LinkEndpointType fromType,
    required String fromId,
    required LinkEndpointType toType,
    required String toId,
    required LinkRelation relation,
    String? whyNote,
    String? antiAnalogy,
  }) async {
    final now = DateTime.now().toUtc();
    final link = _engine.createLink(
      id: 'lnk-${_shortUuid()}',
      fromType: fromType,
      fromId: fromId,
      toType: toType,
      toId: toId,
      relation: relation,
      whyNote: whyNote,
      antiAnalogy: antiAnalogy,
      now: now,
    );

    if (fromType == LinkEndpointType.chapter) {
      final chapter = state.chapters.firstWhere((c) => c.id == fromId);
      final links = [..._outgoingLinksForChapter(fromId), link];
      await _persistChapterBundle(
        chapter.copyWith(updatedAt: now),
        linksOverride: links,
      );
    } else if (fromType == LinkEndpointType.abstraction) {
      final abs = state.abstractions.firstWhere((a) => a.id == fromId);
      final links = [
        ...state.links.where(
          (l) => l.fromType == LinkEndpointType.abstraction && l.fromId == fromId,
        ),
        link,
      ];
      final card = _reviewCardForTarget(ReviewTargetType.abstraction, fromId);
      await _vault!.saveAbstraction(
        abstraction: abs.copyWith(updatedAt: now),
        outgoingLinks: links,
        allAbstractions: state.abstractions,
        reviewCard: card,
      );
      await _index!.upsertAbstractionBundle(
        abstraction: abs.copyWith(updatedAt: now),
        outgoingLinks: links,
        reviewCard: card,
      );
    }

    final affectedAbs = <String>{
      if (fromType == LinkEndpointType.abstraction) fromId,
      if (toType == LinkEndpointType.abstraction) toId,
    };
    await _recomputeAbstractionMaturities(affectedAbs);
    await _refreshStateFromIndex(clearStatusBanner: true);
  }

  Future<void> updateAbstraction({
    required String abstractionId,
    required String title,
    required String plainSummary,
    required String boundaries,
  }) async {
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      throw const DomainValidationException('Название абстракции не может быть пустым.');
    }
    final existing = state.abstractions.firstWhere((a) => a.id == abstractionId);
    final updated = existing.copyWith(
      title: trimmedTitle,
      plainSummary: plainSummary.trim(),
      boundaries: boundaries.trim(),
      updatedAt: DateTime.now().toUtc(),
    );
    final outgoingLinks = state.links
        .where(
          (l) =>
              l.fromType == LinkEndpointType.abstraction &&
              l.fromId == abstractionId,
        )
        .toList(growable: false);
    final card = _reviewCardForTarget(
      ReviewTargetType.abstraction,
      abstractionId,
    );
    final nextAll = state.abstractions
        .map((a) => a.id == abstractionId ? updated : a)
        .toList(growable: false);

    await _vault!.saveAbstraction(
      abstraction: updated,
      outgoingLinks: outgoingLinks,
      allAbstractions: nextAll,
      reviewCard: card,
    );
    await _index!.upsertAbstractionBundle(
      abstraction: updated,
      outgoingLinks: outgoingLinks,
      reviewCard: card,
    );
    await _recomputeAbstractionMaturities({abstractionId});
    await _refreshStateFromIndex(clearStatusBanner: true);
  }

  Future<List<RelatedAbstractionSuggestion>> suggestRelatedAbstractions(
    String chapterId,
  ) async {
    final chapter = state.chapters.firstWhere((c) => c.id == chapterId);
    final captures = _capturesForChapter(chapterId);
    final reflection = _reflectionForChapter(chapterId);

    final queryText = [
      chapter.preQuestion,
      reflection?.userText ?? '',
      for (final c in captures) c.marginCue,
    ].where((s) => s.trim().isNotEmpty).join(' ');

    final ftsHits = await _index!.searchFts(
      queryText,
      entityType: 'abstraction',
      limit: 10,
    );
    final twoHopIds = await _index!.findTwoHopAbstractionIds(
      sourceId: chapter.sourceId,
      chapterId: chapter.id,
    );
    final semanticIds = await _semanticSearcher.findSimilarAbstractionIds(
      queryText,
      limit: 5,
    );

    return _ranker.rank(
      allAbstractions: state.abstractions,
      ftsHits: ftsHits,
      twoHopIds: twoHopIds,
      semanticIds: semanticIds,
      alreadyLinkedIds: _linkedAbstractionIdsForChapter(chapterId),
    );
  }

  Future<List<Abstraction>> searchAbstractions(
    String query, {
    AbstractionMaturity? maturity,
  }) async {
    return _index!.listAbstractions(maturity: maturity, query: query);
  }

  Future<ReviewCard> submitReview({
    required ReviewCard card,
    required ReviewQuality quality,
    String? errorNote,
  }) async {
    final updatedCard = _engine.sm2Scheduler.schedule(
      card: card,
      quality: quality,
      now: DateTime.now(),
      errorNote: errorNote,
    );

    if (card.targetType == ReviewTargetType.chapter) {
      final chapter = state.chapters.firstWhere((c) => c.id == card.targetId);
      await _persistChapterBundle(
        chapter,
        reviewCardOverride: updatedCard,
      );
    } else {
      final abs = state.abstractions.firstWhere((a) => a.id == card.targetId);
      final outgoingLinks = state.links
          .where(
            (l) =>
                l.fromType == LinkEndpointType.abstraction &&
                l.fromId == abs.id,
          )
          .toList(growable: false);
      await _vault!.saveAbstraction(
        abstraction: abs,
        outgoingLinks: outgoingLinks,
        allAbstractions: state.abstractions,
        reviewCard: updatedCard,
      );
      await _index!.upsertAbstractionBundle(
        abstraction: abs,
        outgoingLinks: outgoingLinks,
        reviewCard: updatedCard,
      );
    }

    await _refreshStateFromIndex(clearStatusBanner: true);
    return updatedCard;
  }

  Future<void> rebuildIndexFromMarkdown() async {
    state = state.copyWith(isLoading: true);
    final snapshot = await _vault!.loadAll();
    await _index!.rebuildFromVault(snapshot);
    final warningSuffix = snapshot.warnings.isEmpty
        ? ''
        : ' Предупреждений: ${snapshot.warnings.length}.';
    await _refreshStateFromIndex(
      loadWarnings: snapshot.warnings,
      statusBanner:
          'Индекс SQLite + FTS5 пересобран из Markdown-файлов.$warningSuffix',
    );
  }

  Future<void> resetDemoData() async {
    state = state.copyWith(isLoading: true);
    await _seedService.resetDemoData(_vault!);
    final snapshot = await _vault!.loadAll();
    await _index!.rebuildFromVault(snapshot);
    final survivingAbstractionIds =
        snapshot.abstractions.map((a) => a.id).toSet();
    await _recomputeAbstractionMaturities(survivingAbstractionIds);
    final refreshed = await _vault!.loadAll();
    await _refreshStateFromIndex(
      loadWarnings: refreshed.warnings,
      statusBanner: 'Демо-данные обновлены. Ваши заметки не затронуты.',
    );
  }

  Future<void> chooseVaultDirectory() async {
    final selected = await _fileService.pickVaultDirectory();
    if (selected == null || selected.trim().isEmpty) {
      return;
    }
    final nextSettings = state.settings.copyWith(vaultPath: selected.trim());
    state = state.copyWith(isLoading: true);
    await _openVaultAt(selected.trim(), nextSettings);
    state = state.copyWith(
      statusBanner: 'Хранилище переключено: ${selected.trim()}',
    );
  }

  Future<({String name, String content})?> importTextFile() {
    return _fileService.pickTextOrMarkdownFile();
  }

  Future<void> updateSettings({
    int? inboxWipLimit,
    double? copyPasteThreshold,
    bool? isDarkTheme,
  }) async {
    final next = state.settings.copyWith(
      inboxWipLimit: inboxWipLimit,
      copyPasteThreshold: copyPasteThreshold,
      isDarkTheme: isDarkTheme,
    );
    await _settingsRepository.save(next);
    final wip = _wipPolicy.evaluate(
      allCaptures: state.captures,
      wipLimit: next.inboxWipLimit,
    );
    state = state.copyWith(settings: next, wipStatus: wip);
  }

  Future<void> _persistChapterBundle(
    Chapter chapter, {
    List<Capture>? capturesOverride,
    List<EntityLink>? linksOverride,
    Reflection? reflectionOverride,
    ReviewCard? reviewCardOverride,
    List<Abstraction>? allAbstractionsOverride,
  }) async {
    final captures = capturesOverride ?? _capturesForChapter(chapter.id);
    final outgoingLinks = linksOverride ?? _outgoingLinksForChapter(chapter.id);
    final reflection = reflectionOverride ?? _reflectionForChapter(chapter.id);
    final reviewCard =
        reviewCardOverride ??
        _reviewCardForTarget(ReviewTargetType.chapter, chapter.id);
    final allAbstractions = allAbstractionsOverride ?? state.abstractions;
    final source = state.sources
        .where((s) => s.id == chapter.sourceId)
        .firstOrNull;

    await _vault!.saveChapter(
      chapter: chapter,
      captures: captures,
      outgoingLinks: outgoingLinks,
      allAbstractions: allAbstractions,
      source: source,
      reflection: reflection,
      reviewCard: reviewCard,
    );
    await _index!.upsertChapterBundle(
      chapter: chapter,
      captures: captures,
      outgoingLinks: outgoingLinks,
      reflection: reflection,
      reviewCard: reviewCard,
    );
  }

  Future<void> _recomputeAbstractionMaturities(Set<String> abstractionIds) async {
    if (abstractionIds.isEmpty) {
      return;
    }
    final snapshot = await _vault!.loadAll();
    const evaluator = MaturityEvaluator();
    for (final absId in abstractionIds) {
      Abstraction? abs;
      for (final item in snapshot.abstractions) {
        if (item.id == absId) {
          abs = item;
          break;
        }
      }
      if (abs == null) continue;
      final assessment = evaluator.evaluate(
        abstraction: abs,
        allLinks: snapshot.links,
        allChapters: snapshot.chapters,
        allCaptures: snapshot.captures,
        allReflections: snapshot.reflections,
      );
      if (assessment.maturity != abs.maturity) {
        final updated = abs.copyWith(
          maturity: assessment.maturity,
          updatedAt: DateTime.now().toUtc(),
        );
        final outgoing = snapshot.links
            .where(
              (l) =>
                  l.fromType == LinkEndpointType.abstraction &&
                  l.fromId == absId,
            )
            .toList(growable: false);
        ReviewCard? card;
        for (final c in snapshot.reviewCards) {
          if (c.targetType == ReviewTargetType.abstraction &&
              c.targetId == absId) {
            card = c;
            break;
          }
        }
        await _vault!.saveAbstraction(
          abstraction: updated,
          outgoingLinks: outgoing,
          allAbstractions: snapshot.abstractions,
          reviewCard: card,
        );
        await _index!.upsertAbstractionBundle(
          abstraction: updated,
          outgoingLinks: outgoing,
          reviewCard: card,
        );
      }
    }
  }

  List<Capture> _capturesForChapter(String chapterId) {
    return state.captures
        .where((c) => c.chapterId == chapterId)
        .toList(growable: false);
  }

  List<EntityLink> _outgoingLinksForChapter(String chapterId) {
    final capIds = _capturesForChapter(chapterId).map((c) => c.id).toSet();
    return state.links
        .where(
          (l) =>
              (l.fromType == LinkEndpointType.chapter &&
                  l.fromId == chapterId) ||
              (l.fromType == LinkEndpointType.capture &&
                  capIds.contains(l.fromId)),
        )
        .toList(growable: false);
  }

  Reflection? _reflectionForChapter(String chapterId) {
    for (final refl in state.reflections) {
      if (refl.chapterId == chapterId) return refl;
    }
    return null;
  }

  ReviewCard? _reviewCardForTarget(
    ReviewTargetType targetType,
    String targetId,
  ) {
    for (final card in state.reviewCards) {
      if (card.targetType == targetType && card.targetId == targetId) {
        return card;
      }
    }
    return null;
  }

  Set<String> _linkedAbstractionIdsForChapter(String chapterId) {
    final ids = <String>{};
    for (final cap in _capturesForChapter(chapterId)) {
      if (cap.abstractionId != null) {
        ids.add(cap.abstractionId!);
      }
    }
    for (final link in _outgoingLinksForChapter(chapterId)) {
      if (link.toType == LinkEndpointType.abstraction) {
        ids.add(link.toId);
      }
    }
    return ids;
  }

  String _shortUuid() => _uuid.v4().substring(0, 8);

  @override
  void dispose() {
    _index?.close();
    super.dispose();
  }
}
