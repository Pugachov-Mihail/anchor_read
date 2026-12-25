import '../entities/abstraction.dart';
import '../entities/capture.dart';
import '../entities/chapter.dart';
import '../entities/entity_link.dart';
import '../entities/reflection.dart';
import '../entities/review_card.dart';
import '../entities/source.dart';
import '../entities/vault_snapshot.dart';

/// Search match returned by the FTS5 index.
class SearchHit {
  const SearchHit({
    required this.entityType,
    required this.entityId,
    required this.title,
    required this.snippet,
    required this.rank,
  });

  final String entityType;
  final String entityId;
  final String title;
  final String snippet;
  final double rank;
}

/// Rebuildable local SQLite + FTS5 query index contract.
abstract interface class IndexRepository {
  Future<void> initialize();

  Future<void> close();

  Future<void> rebuildFromVault(VaultSnapshot snapshot);

  Future<void> upsertSource(Source source);

  Future<void> upsertChapterBundle({
    required Chapter chapter,
    required List<Capture> captures,
    required List<EntityLink> outgoingLinks,
    Reflection? reflection,
    ReviewCard? reviewCard,
  });

  Future<void> upsertAbstractionBundle({
    required Abstraction abstraction,
    required List<EntityLink> outgoingLinks,
    ReviewCard? reviewCard,
  });

  Future<List<Source>> listSources();

  Future<List<Chapter>> listChapters({String? sourceId});

  Future<List<Capture>> listCaptures({
    String? chapterId,
    CaptureStatus? status,
  });

  Future<List<Abstraction>> listAbstractions({
    AbstractionMaturity? maturity,
    String? query,
  });

  Future<List<EntityLink>> listLinks({
    LinkEndpointType? fromType,
    String? fromId,
    LinkEndpointType? toType,
    String? toId,
  });

  Future<Reflection?> getReflectionForChapter(String chapterId);

  Future<List<Reflection>> listReflections();

  Future<List<ReviewCard>> listReviewCards({DateTime? dueOnOrBefore});

  Future<ReviewCard?> getReviewCardForTarget(
    ReviewTargetType targetType,
    String targetId,
  );

  Future<List<SearchHit>> searchFts(
    String query, {
    String? entityType,
    int limit = 20,
  });

  /// Finds abstraction IDs within 2 graph hops from the given source/chapter.
  Future<Set<String>> findTwoHopAbstractionIds({
    required String sourceId,
    required String chapterId,
  });
}
