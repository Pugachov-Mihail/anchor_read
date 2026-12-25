import '../entities/abstraction.dart';
import '../entities/capture.dart';
import '../entities/chapter.dart';
import '../entities/entity_link.dart';
import '../entities/reflection.dart';
import 'jargon_check.dart';

/// Detailed breakdown explaining why an abstraction received its maturity level.
class MaturityAssessment {
  const MaturityAssessment({
    required this.maturity,
    required this.distinctSourceCount,
    required this.linkCount,
    required this.hasPlainSummary,
    required this.hasBoundaries,
    required this.hasExample,
    required this.hasJargonBias,
  });

  final AbstractionMaturity maturity;
  final int distinctSourceCount;
  final int linkCount;
  final bool hasPlainSummary;
  final bool hasBoundaries;
  final bool hasExample;
  final bool hasJargonBias;
}

/// Evaluates whether an [Abstraction] is `seed`, `draft`, or `solid`.
class MaturityEvaluator {
  const MaturityEvaluator({
    this.jargonCheck = const JargonCheck(),
  });

  final JargonCheck jargonCheck;

  MaturityAssessment evaluate({
    required Abstraction abstraction,
    required List<EntityLink> allLinks,
    required List<Chapter> allChapters,
    required List<Capture> allCaptures,
    required List<Reflection> allReflections,
  }) {
    final chapterById = {
      for (final chapter in allChapters) chapter.id: chapter,
    };
    final captureById = {
      for (final capture in allCaptures) capture.id: capture,
    };
    final reflectionByChapterId = {
      for (final reflection in allReflections) reflection.chapterId: reflection,
    };

    final touchingLinks = allLinks.where((link) {
      final isOutgoing = link.fromType == LinkEndpointType.abstraction &&
          link.fromId == abstraction.id;
      final isIncoming = link.toType == LinkEndpointType.abstraction &&
          link.toId == abstraction.id;
      return isOutgoing || isIncoming;
    }).toList(growable: false);

    final directCaptures = allCaptures
        .where(
          (capture) =>
              capture.abstractionId == abstraction.id &&
              capture.status != CaptureStatus.dropped,
        )
        .toList(growable: false);

    final distinctSources = <String>{};
    final touchedChapterIds = <String>{};
    var hasExample = false;
    var hasLiveOwnExample = false;

    for (final link in touchingLinks) {
      if (link.relation == LinkRelation.example) {
        hasExample = true;
      }
      _collectSourceFromEndpoint(
        type: link.fromType,
        id: link.fromId,
        abstractionId: abstraction.id,
        chapterById: chapterById,
        captureById: captureById,
        distinctSources: distinctSources,
        touchedChapterIds: touchedChapterIds,
      );
      _collectSourceFromEndpoint(
        type: link.toType,
        id: link.toId,
        abstractionId: abstraction.id,
        chapterById: chapterById,
        captureById: captureById,
        distinctSources: distinctSources,
        touchedChapterIds: touchedChapterIds,
      );
    }

    for (final capture in directCaptures) {
      touchedChapterIds.add(capture.chapterId);
      final chapter = chapterById[capture.chapterId];
      if (chapter != null) {
        distinctSources.add(chapter.sourceId);
      }
    }

    var anyChapterHasJargonBias = false;
    for (final chapterId in touchedChapterIds) {
      final reflection = reflectionByChapterId[chapterId];
      if (reflection == null) {
        continue;
      }
      if (reflection.hasOwnExample &&
          reflection.exampleNote.trim().isNotEmpty) {
        hasExample = true;
        hasLiveOwnExample = true;
      }
      final chapter = chapterById[chapterId];
      final sourceChapterIds = chapter == null
          ? <String>{chapterId}
          : allChapters
              .where((item) => item.sourceId == chapter.sourceId)
              .map((item) => item.id)
              .toSet();
      final relevantCaptures = allCaptures
          .where((capture) => sourceChapterIds.contains(capture.chapterId))
          .toList(growable: false);
      final check = jargonCheck.evaluate(
        reflection: reflection,
        chapterAndSourceCaptures: relevantCaptures,
      );
      if (check.hasJargonBias) {
        anyChapterHasJargonBias = true;
      }
    }

    // If at least one linked reflection provides a live concrete example,
    // another chapter's bare terminology does not falsely block `solid`.
    final hasJargonBias = anyChapterHasJargonBias && !hasLiveOwnExample;
    final hasPlainSummary = abstraction.plainSummary.trim().isNotEmpty;
    final hasBoundaries = abstraction.boundaries.trim().isNotEmpty;
    final totalConnectionCount = touchingLinks.length + directCaptures.length;

    final AbstractionMaturity maturity;
    if (!hasPlainSummary || totalConnectionCount < 2 || !hasExample) {
      maturity = AbstractionMaturity.seed;
    } else if (distinctSources.length >= 2 &&
        hasBoundaries &&
        hasLiveOwnExample &&
        !hasJargonBias) {
      maturity = AbstractionMaturity.solid;
    } else {
      maturity = AbstractionMaturity.draft;
    }

    return MaturityAssessment(
      maturity: maturity,
      distinctSourceCount: distinctSources.length,
      linkCount: totalConnectionCount,
      hasPlainSummary: hasPlainSummary,
      hasBoundaries: hasBoundaries,
      hasExample: hasExample,
      hasJargonBias: hasJargonBias,
    );
  }

  void _collectSourceFromEndpoint({
    required LinkEndpointType type,
    required String id,
    required String abstractionId,
    required Map<String, Chapter> chapterById,
    required Map<String, Capture> captureById,
    required Set<String> distinctSources,
    required Set<String> touchedChapterIds,
  }) {
    if (type == LinkEndpointType.abstraction && id == abstractionId) {
      return;
    }
    switch (type) {
      case LinkEndpointType.source:
        distinctSources.add(id);
      case LinkEndpointType.chapter:
        touchedChapterIds.add(id);
        final chapter = chapterById[id];
        if (chapter != null) {
          distinctSources.add(chapter.sourceId);
        }
      case LinkEndpointType.capture:
        final capture = captureById[id];
        if (capture != null) {
          touchedChapterIds.add(capture.chapterId);
          final chapter = chapterById[capture.chapterId];
          if (chapter != null) {
            distinctSources.add(chapter.sourceId);
          }
        }
      case LinkEndpointType.abstraction:
        break;
    }
  }
}
