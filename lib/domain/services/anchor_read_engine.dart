import '../entities/capture.dart';
import '../entities/chapter.dart';
import '../entities/entity_link.dart';
import '../entities/reflection.dart';
import '../entities/review_card.dart';
import '../heuristics/copy_paste_detector.dart';
import '../heuristics/jargon_check.dart';
import '../heuristics/maturity_evaluator.dart';
import '../heuristics/sm2_scheduler.dart';

/// Domain validation error raised when a workflow invariant is violated.
class DomainValidationException implements Exception {
  const DomainValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Pure-Dart domain coordinator enforcing AnchorRead reading, capture,
/// reflection, linking, and review invariants.
class AnchorReadEngine {
  const AnchorReadEngine({
    this.copyPasteDetector = const CopyPasteDetector(),
    this.jargonCheck = const JargonCheck(),
    this.maturityEvaluator = const MaturityEvaluator(),
    this.sm2Scheduler = const Sm2Scheduler(),
  });

  final CopyPasteDetector copyPasteDetector;
  final JargonCheck jargonCheck;
  final MaturityEvaluator maturityEvaluator;
  final Sm2Scheduler sm2Scheduler;

  void ensureChapterHasContract(Chapter chapter) {
    if (chapter.preQuestion.trim().isEmpty) {
      throw const DomainValidationException(
        'Сначала задайте вопрос контракта главы перед захватом или закрытием.',
      );
    }
  }

  Chapter createChapterContract({
    required String id,
    required String sourceId,
    required String sourceTitle,
    required String title,
    required String body,
    required String preQuestion,
    String? preGuess,
    required int confidenceBefore,
    required DateTime now,
    ChapterContentMode contentMode = ChapterContentMode.markdown,
    int? pageStart,
    int? pageEnd,
  }) {
    final trimmedTitle = title.trim();
    final trimmedQuestion = preQuestion.trim();
    if (trimmedTitle.isEmpty) {
      throw const DomainValidationException('Введите название главы.');
    }
    if (trimmedQuestion.isEmpty) {
      throw const DomainValidationException(
        'Задайте вопрос контракта главы до начала чтения.',
      );
    }
    if (contentMode == ChapterContentMode.pdfRange) {
      if (pageStart == null || pageEnd == null || pageStart < 1 || pageEnd < pageStart) {
        throw const DomainValidationException(
          'Укажите корректный диапазон страниц PDF (от >= 1, до >= от).',
        );
      }
    }

    return Chapter(
      id: id,
      sourceId: sourceId,
      sourceTitle: sourceTitle.trim(),
      title: trimmedTitle,
      body: body,
      status: ChapterStatus.reading,
      preQuestion: trimmedQuestion,
      preGuess: preGuess?.trim().isEmpty == true ? null : preGuess?.trim(),
      confidenceBefore: confidenceBefore.clamp(1, 5),
      createdAt: now,
      updatedAt: now,
      contentMode: contentMode,
      pageStart: contentMode == ChapterContentMode.pdfRange ? pageStart : null,
      pageEnd: contentMode == ChapterContentMode.pdfRange ? pageEnd : null,
    );
  }

  Chapter createPdfBatchChapter({
    required String id,
    required String sourceId,
    required String sourceTitle,
    required String title,
    required int pageStart,
    required int pageEnd,
    String preQuestion = '',
    bool allowDeferredPreQuestion = false,
    String? preGuess,
    int confidenceBefore = 3,
    required DateTime now,
  }) {
    final trimmedTitle = title.trim();
    final trimmedQuestion = preQuestion.trim();
    if (trimmedTitle.isEmpty) {
      throw const DomainValidationException('Введите название главы.');
    }
    if (!allowDeferredPreQuestion && trimmedQuestion.isEmpty) {
      throw const DomainValidationException(
        'Задайте вопрос контракта главы до начала чтения.',
      );
    }
    if (pageStart < 1 || pageEnd < pageStart) {
      throw const DomainValidationException(
        'Укажите корректный диапазон страниц PDF (от >= 1, до >= от).',
      );
    }

    return Chapter(
      id: id,
      sourceId: sourceId,
      sourceTitle: sourceTitle.trim(),
      title: trimmedTitle,
      body: '',
      status: ChapterStatus.reading,
      preQuestion: trimmedQuestion,
      preGuess: preGuess?.trim().isEmpty == true ? null : preGuess?.trim(),
      confidenceBefore: confidenceBefore.clamp(1, 5),
      createdAt: now,
      updatedAt: now,
      contentMode: ChapterContentMode.pdfRange,
      pageStart: pageStart,
      pageEnd: pageEnd,
    );
  }

  Capture createCapture({
    required String id,
    required String chapterId,
    required CaptureKind kind,
    required String text,
    required String marginCue,
    String? abstractionId,
    int? pageNumber,
    int? printedPage,
    String? chapterPreQuestion,
    required DateTime now,
  }) {
    if (chapterPreQuestion != null && chapterPreQuestion.trim().isEmpty) {
      throw const DomainValidationException(
        'Сначала задайте вопрос контракта главы перед захватом зацепок.',
      );
    }
    final trimmedText = text.trim();
    final trimmedCue = marginCue.trim();
    if (trimmedText.isEmpty) {
      throw const DomainValidationException(
        'Выделите или вставьте фрагмент текста.',
      );
    }
    if (trimmedCue.isEmpty) {
      throw const DomainValidationException(
        'Укажите короткий крючок на полях («зачем сохранил»).',
      );
    }
    if (trimmedCue.length > maxMarginCueLength) {
      throw const DomainValidationException(
        'Крючок на полях не должен превышать $maxMarginCueLength символов.',
      );
    }

    return Capture(
      id: id,
      chapterId: chapterId,
      kind: kind,
      text: trimmedText,
      marginCue: trimmedCue,
      status: abstractionId == null
          ? CaptureStatus.inbox
          : CaptureStatus.distilled,
      abstractionId: abstractionId,
      createdAt: now,
      pageNumber: pageNumber,
      printedPage: printedPage,
    );
  }

  EntityLink createLink({
    required String id,
    required LinkEndpointType fromType,
    required String fromId,
    required LinkEndpointType toType,
    required String toId,
    required LinkRelation relation,
    String? whyNote,
    String? antiAnalogy,
    required DateTime now,
  }) {
    if (relation == LinkRelation.analogy &&
        (antiAnalogy == null || antiAnalogy.trim().isEmpty)) {
      throw const DomainValidationException(
        'Для связи типа «Аналогия» обязательно заполните поле «Где эта аналогия врёт».',
      );
    }
    return EntityLink(
      id: id,
      fromType: fromType,
      fromId: fromId,
      toType: toType,
      toId: toId,
      relation: relation,
      whyNote: whyNote?.trim().isEmpty == true ? null : whyNote?.trim(),
      antiAnalogy:
          antiAnalogy?.trim().isEmpty == true ? null : antiAnalogy?.trim(),
      createdAt: now,
    );
  }

  /// Creates a reflection from the Blind Closure screen and schedules the
  /// chapter's first SM-2 review if it does not yet have a card.
  ({
    Chapter chapter,
    Reflection reflection,
    CopyPasteResult copyPasteResult,
    JargonCheckResult jargonResult,
    ReviewCard reviewCard,
  }) completeBlindClosure({
    required Chapter chapter,
    required List<Capture> chapterCaptures,
    required String reflectionId,
    required String userText,
    required SurpriseLevel surpriseLevel,
    required String openQuestion,
    required double copyPasteThreshold,
    required DateTime now,
    ReviewCard? existingReviewCard,
  }) {
    ensureChapterHasContract(chapter);
    final trimmedReflection = userText.trim();
    if (trimmedReflection.isEmpty) {
      throw const DomainValidationException(
        'Напишите вывод своими словами перед сохранением.',
      );
    }

    final copyPaste = copyPasteDetector.analyze(
      reflectionText: trimmedReflection,
      captures: chapterCaptures,
      threshold: copyPasteThreshold,
    );

    final reflection = Reflection(
      id: reflectionId,
      chapterId: chapter.id,
      userText: trimmedReflection,
      overlapRatio: copyPaste.overlapRatio,
      hasOwnExample: false,
      preservedConstraints: false,
      explainableWithoutJargon: false,
      openQuestion: openQuestion.trim(),
      createdAt: now,
    );

    final jargon = jargonCheck.evaluate(
      reflection: reflection,
      chapterAndSourceCaptures: chapterCaptures,
    );

    final updatedChapter = chapter.copyWith(
      status: ChapterStatus.distilled,
      surpriseLevel: surpriseLevel,
      updatedAt: now,
    );

    final baseDay = DateTime.utc(now.year, now.month, now.day);
    final reviewCard = existingReviewCard ??
        ReviewCard(
          id: 'rev-ch-${chapter.id}',
          targetType: ReviewTargetType.chapter,
          targetId: chapter.id,
          promptType: ReviewPromptType.chapterQuestion,
          nextDueAt: baseDay.add(const Duration(days: 1)),
          intervalDays: 1,
          easeFactor: Sm2Scheduler.defaultEaseFactor,
          repetitions: 0,
        );

    return (
      chapter: updatedChapter,
      reflection: reflection,
      copyPasteResult: copyPaste,
      jargonResult: jargon,
      reviewCard: reviewCard,
    );
  }
}
