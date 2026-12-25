/// Kind of knowledge target scheduled for active recall.
enum ReviewTargetType {
  chapter('chapter'),
  abstraction('abstraction');

  const ReviewTargetType(this.storageKey);
  final String storageKey;

  static ReviewTargetType fromStorageKey(String? value) {
    return ReviewTargetType.values.firstWhere(
      (item) => item.storageKey == value,
      orElse: () => ReviewTargetType.chapter,
    );
  }
}

/// Prompt strategy displayed before revealing the user's answer.
enum ReviewPromptType {
  chapterQuestion('chapter_question'),
  abstractionExplain('abstraction_explain');

  const ReviewPromptType(this.storageKey);
  final String storageKey;

  static ReviewPromptType fromStorageKey(String? value) {
    return ReviewPromptType.values.firstWhere(
      (item) => item.storageKey == value,
      orElse: () => ReviewPromptType.chapterQuestion,
    );
  }
}

/// Self-assessment grades driving SM-2 interval calculation.
enum ReviewQuality {
  again,
  hard,
  good,
  easy,
}

/// Spaced repetition scheduling state for a chapter question or abstraction.
class ReviewCard {
  const ReviewCard({
    required this.id,
    required this.targetType,
    required this.targetId,
    required this.promptType,
    required this.nextDueAt,
    required this.intervalDays,
    required this.easeFactor,
    required this.repetitions,
    this.lastErrorNote,
  });

  final String id;
  final ReviewTargetType targetType;
  final String targetId;
  final ReviewPromptType promptType;
  final DateTime nextDueAt;
  final int intervalDays;
  final double easeFactor;
  final int repetitions;
  final String? lastErrorNote;

  bool isDueOn(DateTime date) {
    final normalizedDate = DateTime.utc(date.year, date.month, date.day);
    final normalizedDue = DateTime.utc(
      nextDueAt.year,
      nextDueAt.month,
      nextDueAt.day,
    );
    return !normalizedDue.isAfter(normalizedDate);
  }

  ReviewCard copyWith({
    String? id,
    ReviewTargetType? targetType,
    String? targetId,
    ReviewPromptType? promptType,
    DateTime? nextDueAt,
    int? intervalDays,
    double? easeFactor,
    int? repetitions,
    String? lastErrorNote,
    bool clearLastErrorNote = false,
  }) {
    return ReviewCard(
      id: id ?? this.id,
      targetType: targetType ?? this.targetType,
      targetId: targetId ?? this.targetId,
      promptType: promptType ?? this.promptType,
      nextDueAt: nextDueAt ?? this.nextDueAt,
      intervalDays: intervalDays ?? this.intervalDays,
      easeFactor: easeFactor ?? this.easeFactor,
      repetitions: repetitions ?? this.repetitions,
      lastErrorNote:
          clearLastErrorNote ? null : (lastErrorNote ?? this.lastErrorNote),
    );
  }
}
