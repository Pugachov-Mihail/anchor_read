/// Extension point for future local or offline embedding-based semantic search.
///
/// The MVP relies exclusively on [NoOpSemanticSearcher] with zero AI models.
abstract interface class SemanticSearcher {
  Future<List<String>> findSimilarAbstractionIds(
    String queryText, {
    int limit = 5,
  });
}

/// Default zero-AI implementation returning no semantic matches.
class NoOpSemanticSearcher implements SemanticSearcher {
  const NoOpSemanticSearcher();

  @override
  Future<List<String>> findSimilarAbstractionIds(
    String queryText, {
    int limit = 5,
  }) async {
    return const [];
  }
}
