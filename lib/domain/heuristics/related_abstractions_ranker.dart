import '../entities/abstraction.dart';
import '../repositories/index_repository.dart';

/// Ranked candidate abstraction suggested for linking after chapter reflection.
class RelatedAbstractionSuggestion {
  const RelatedAbstractionSuggestion({
    required this.abstraction,
    required this.score,
    required this.reason,
  });

  final Abstraction abstraction;
  final double score;
  final String reason;
}

/// Combines FTS5 BM25 hits, 2-hop graph proximity, and optional semantic matches.
class RelatedAbstractionsRanker {
  const RelatedAbstractionsRanker();

  List<RelatedAbstractionSuggestion> rank({
    required List<Abstraction> allAbstractions,
    required List<SearchHit> ftsHits,
    required Set<String> twoHopIds,
    required List<String> semanticIds,
    Set<String> alreadyLinkedIds = const {},
    int limit = 6,
  }) {
    final byId = {
      for (final item in allAbstractions) item.id: item,
    };
    final scores = <String, double>{};
    final reasons = <String, List<String>>{};

    for (var i = 0; i < ftsHits.length; i++) {
      final hit = ftsHits[i];
      if (!byId.containsKey(hit.entityId) ||
          alreadyLinkedIds.contains(hit.entityId)) {
        continue;
      }
      final boost = 10.0 / (i + 1);
      scores[hit.entityId] = (scores[hit.entityId] ?? 0) + boost;
      reasons.putIfAbsent(hit.entityId, () => []).add('Совпадение по тексту');
    }

    for (final id in twoHopIds) {
      if (!byId.containsKey(id) || alreadyLinkedIds.contains(id)) {
        continue;
      }
      scores[id] = (scores[id] ?? 0) + 4.5;
      reasons.putIfAbsent(id, () => []).add('Общий источник / связь в 2 шага');
    }

    for (var i = 0; i < semanticIds.length; i++) {
      final id = semanticIds[i];
      if (!byId.containsKey(id) || alreadyLinkedIds.contains(id)) {
        continue;
      }
      scores[id] = (scores[id] ?? 0) + (6.0 / (i + 1));
      reasons.putIfAbsent(id, () => []).add('Семантическое сходство');
    }

    final ranked = scores.entries
        .map(
          (entry) => RelatedAbstractionSuggestion(
            abstraction: byId[entry.key]!,
            score: entry.value,
            reason: (reasons[entry.key] ?? const []).toSet().join(' • '),
          ),
        )
        .toList(growable: false)
      ..sort((a, b) => b.score.compareTo(a.score));

    return ranked.take(limit).toList(growable: false);
  }
}
