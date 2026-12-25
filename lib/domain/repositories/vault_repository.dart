import '../entities/abstraction.dart';
import '../entities/capture.dart';
import '../entities/chapter.dart';
import '../entities/entity_link.dart';
import '../entities/reflection.dart';
import '../entities/review_card.dart';
import '../entities/source.dart';
import '../entities/vault_snapshot.dart';

/// Persistence contract for the local-first Markdown + YAML vault.
abstract interface class VaultRepository {
  Future<void> ensureStructure();

  Future<VaultSnapshot> loadAll();

  Future<void> saveSource(
    Source source, {
    List<EntityLink> outgoingLinks = const [],
  });

  Future<void> deleteSource(String sourceId);

  Future<void> saveChapter({
    required Chapter chapter,
    required List<Capture> captures,
    required List<EntityLink> outgoingLinks,
    required List<Abstraction> allAbstractions,
    Source? source,
    Reflection? reflection,
    ReviewCard? reviewCard,
  });

  Future<void> deleteChapter(String chapterId);

  Future<void> saveAbstraction({
    required Abstraction abstraction,
    required List<EntityLink> outgoingLinks,
    required List<Abstraction> allAbstractions,
    ReviewCard? reviewCard,
  });

  Future<void> deleteAbstraction(String abstractionId);

  Future<void> deleteEntitiesWithIdPrefix(String prefix);
}
