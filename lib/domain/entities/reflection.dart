/// User's blind-written chapter summary and self-check verification results.
class Reflection {
  const Reflection({
    required this.id,
    required this.chapterId,
    required this.userText,
    required this.overlapRatio,
    required this.hasOwnExample,
    this.exampleNote = '',
    required this.preservedConstraints,
    this.boundaryNote = '',
    required this.explainableWithoutJargon,
    this.openQuestion = '',
    required this.createdAt,
  });

  final String id;
  final String chapterId;
  final String userText;
  final double overlapRatio;
  final bool hasOwnExample;
  final String exampleNote;
  final bool preservedConstraints;
  final String boundaryNote;
  final bool explainableWithoutJargon;
  final String openQuestion;
  final DateTime createdAt;

  Reflection copyWith({
    String? id,
    String? chapterId,
    String? userText,
    double? overlapRatio,
    bool? hasOwnExample,
    String? exampleNote,
    bool? preservedConstraints,
    String? boundaryNote,
    bool? explainableWithoutJargon,
    String? openQuestion,
    DateTime? createdAt,
  }) {
    return Reflection(
      id: id ?? this.id,
      chapterId: chapterId ?? this.chapterId,
      userText: userText ?? this.userText,
      overlapRatio: overlapRatio ?? this.overlapRatio,
      hasOwnExample: hasOwnExample ?? this.hasOwnExample,
      exampleNote: exampleNote ?? this.exampleNote,
      preservedConstraints: preservedConstraints ?? this.preservedConstraints,
      boundaryNote: boundaryNote ?? this.boundaryNote,
      explainableWithoutJargon:
          explainableWithoutJargon ?? this.explainableWithoutJargon,
      openQuestion: openQuestion ?? this.openQuestion,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
