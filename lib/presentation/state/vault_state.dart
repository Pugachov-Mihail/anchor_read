import '../../data/pdf/pdf_vault_storage.dart';
import '../../domain/entities/abstraction.dart';
import '../../domain/entities/capture.dart';
import '../../domain/entities/chapter.dart';
import '../../domain/entities/entity_link.dart';
import '../../domain/entities/reflection.dart';
import '../../domain/entities/review_card.dart';
import '../../domain/entities/source.dart';
import '../../domain/heuristics/copy_paste_detector.dart';
import '../../domain/heuristics/jargon_check.dart';
import '../../domain/heuristics/related_abstractions_ranker.dart';
import '../../domain/heuristics/wip_limit_policy.dart';
import '../../domain/repositories/settings_repository.dart';

/// Session output returned after submitting Blind Chapter Closure.
class BlindClosureOutcome {
  const BlindClosureOutcome({
    required this.chapter,
    required this.reflection,
    required this.copyPasteResult,
    required this.jargonResult,
    required this.suggestions,
  });

  final Chapter chapter;
  final Reflection reflection;
  final CopyPasteResult copyPasteResult;
  final JargonCheckResult jargonResult;
  final List<RelatedAbstractionSuggestion> suggestions;
}

/// Outcome of attempting to add a capture with soft WIP limit enforcement.
class CaptureAttemptOutcome {
  const CaptureAttemptOutcome({
    this.savedCapture,
    this.wipLimitTriggered = false,
    this.wipStatus,
  });

  final Capture? savedCapture;
  final bool wipLimitTriggered;
  final WipLimitStatus? wipStatus;
}

/// Immutable UI state managed by [VaultController].
class VaultUiState {
  const VaultUiState({
    this.isLoading = true,
    this.statusBanner,
    this.vaultPath = '',
    this.settings = const AppSettings(),
    this.sources = const [],
    this.chapters = const [],
    this.captures = const [],
    this.abstractions = const [],
    this.links = const [],
    this.reflections = const [],
    this.reviewCards = const [],
    this.selectedSourceId,
    this.selectedChapterId,
    this.selectedAbstractionId,
    this.loadWarnings = const [],
    this.pdfAvailabilityBySourceId = const {},
    this.requestedPdfJump,
    this.wipStatus = const WipLimitStatus(
      inboxCount: 0,
      wipLimit: 7,
      oldestInboxCaptures: [],
    ),
  });

  final bool isLoading;
  final String? statusBanner;
  final String vaultPath;
  final AppSettings settings;
  final List<Source> sources;
  final List<Chapter> chapters;
  final List<Capture> captures;
  final List<Abstraction> abstractions;
  final List<EntityLink> links;
  final List<Reflection> reflections;
  final List<ReviewCard> reviewCards;
  final String? selectedSourceId;
  final String? selectedChapterId;
  final String? selectedAbstractionId;
  final List<String> loadWarnings;
  final Map<String, PdfFileAvailability> pdfAvailabilityBySourceId;
  final ({String chapterId, int pageNumber})? requestedPdfJump;
  final WipLimitStatus wipStatus;

  Source? get selectedSource {
    for (final item in sources) {
      if (item.id == selectedSourceId) return item;
    }
    return sources.isEmpty ? null : sources.first;
  }

  Chapter? get selectedChapter {
    for (final item in chapters) {
      if (item.id == selectedChapterId) return item;
    }
    final source = selectedSource;
    if (source == null) {
      return chapters.isEmpty ? null : chapters.first;
    }
    for (final item in chapters) {
      if (item.sourceId == source.id) return item;
    }
    return chapters.isEmpty ? null : chapters.first;
  }

  Abstraction? get selectedAbstraction {
    for (final item in abstractions) {
      if (item.id == selectedAbstractionId) return item;
    }
    return abstractions.isEmpty ? null : abstractions.first;
  }

  List<Capture> get inboxCaptures => captures
      .where((capture) => capture.status == CaptureStatus.inbox)
      .toList(growable: false);

  List<ReviewCard> dueReviewCardsOn(DateTime date) => reviewCards
      .where((card) => card.isDueOn(date))
      .toList(growable: false);

  List<({Chapter chapter, String question})> get openQuestions {
    final chapterMap = {for (final ch in chapters) ch.id: ch};
    final result = <({Chapter chapter, String question})>[];
    for (final refl in reflections) {
      final q = refl.openQuestion.trim();
      final ch = chapterMap[refl.chapterId];
      if (q.isNotEmpty && ch != null) {
        result.add((chapter: ch, question: q));
      }
    }
    return result;
  }

  VaultUiState copyWith({
    bool? isLoading,
    String? statusBanner,
    bool clearStatusBanner = false,
    String? vaultPath,
    AppSettings? settings,
    List<Source>? sources,
    List<Chapter>? chapters,
    List<Capture>? captures,
    List<Abstraction>? abstractions,
    List<EntityLink>? links,
    List<Reflection>? reflections,
    List<ReviewCard>? reviewCards,
    String? selectedSourceId,
    bool clearSelectedSource = false,
    String? selectedChapterId,
    bool clearSelectedChapter = false,
    String? selectedAbstractionId,
    bool clearSelectedAbstraction = false,
    List<String>? loadWarnings,
    Map<String, PdfFileAvailability>? pdfAvailabilityBySourceId,
    ({String chapterId, int pageNumber})? requestedPdfJump,
    bool clearRequestedPdfJump = false,
    WipLimitStatus? wipStatus,
  }) {
    return VaultUiState(
      isLoading: isLoading ?? this.isLoading,
      statusBanner:
          clearStatusBanner ? null : (statusBanner ?? this.statusBanner),
      vaultPath: vaultPath ?? this.vaultPath,
      settings: settings ?? this.settings,
      sources: sources ?? this.sources,
      chapters: chapters ?? this.chapters,
      captures: captures ?? this.captures,
      abstractions: abstractions ?? this.abstractions,
      links: links ?? this.links,
      reflections: reflections ?? this.reflections,
      reviewCards: reviewCards ?? this.reviewCards,
      selectedSourceId: clearSelectedSource
          ? null
          : (selectedSourceId ?? this.selectedSourceId),
      selectedChapterId: clearSelectedChapter
          ? null
          : (selectedChapterId ?? this.selectedChapterId),
      selectedAbstractionId: clearSelectedAbstraction
          ? null
          : (selectedAbstractionId ?? this.selectedAbstractionId),
      loadWarnings: loadWarnings ?? this.loadWarnings,
      pdfAvailabilityBySourceId:
          pdfAvailabilityBySourceId ?? this.pdfAvailabilityBySourceId,
      requestedPdfJump: clearRequestedPdfJump
          ? null
          : (requestedPdfJump ?? this.requestedPdfJump),
      wipStatus: wipStatus ?? this.wipStatus,
    );
  }
}
