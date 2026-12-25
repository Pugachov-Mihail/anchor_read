/// Maturity level of a concept abstraction based on grounding and boundaries.
enum AbstractionMaturity {
  seed('seed'),
  draft('draft'),
  solid('solid');

  const AbstractionMaturity(this.storageKey);
  final String storageKey;

  static AbstractionMaturity fromStorageKey(String? value) {
    return AbstractionMaturity.values.firstWhere(
      (item) => item.storageKey == value,
      orElse: () => AbstractionMaturity.seed,
    );
  }
}

/// A reusable mental model or concept distilled across captures and chapters.
class Abstraction {
  const Abstraction({
    required this.id,
    required this.title,
    required this.plainSummary,
    required this.boundaries,
    required this.maturity,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String plainSummary;
  final String boundaries;
  final AbstractionMaturity maturity;
  final DateTime createdAt;
  final DateTime updatedAt;

  Abstraction copyWith({
    String? id,
    String? title,
    String? plainSummary,
    String? boundaries,
    AbstractionMaturity? maturity,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Abstraction(
      id: id ?? this.id,
      title: title ?? this.title,
      plainSummary: plainSummary ?? this.plainSummary,
      boundaries: boundaries ?? this.boundaries,
      maturity: maturity ?? this.maturity,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
