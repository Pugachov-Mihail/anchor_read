/// Storage/render mode for chapter source content.
enum ChapterContentMode {
  markdown('markdown'),
  pdfRange('pdfRange');

  const ChapterContentMode(this.storageKey);
  final String storageKey;

  static ChapterContentMode fromStorageKey(String? value) {
    return ChapterContentMode.values.firstWhere(
      (item) => item.storageKey == value,
      orElse: () => ChapterContentMode.markdown,
    );
  }
}

/// Lifecycle stage of a chapter within the active reading workflow.
enum ChapterStatus {
  reading('reading'),
  inbox('inbox'),
  distilled('distilled');

  const ChapterStatus(this.storageKey);
  final String storageKey;

  static ChapterStatus fromStorageKey(String? value) {
    return ChapterStatus.values.firstWhere(
      (item) => item.storageKey == value,
      orElse: () => ChapterStatus.reading,
    );
  }
}

/// Self-reported discrepancy between pre-reading guess and chapter findings.
enum SurpriseLevel {
  confirmed('confirmed'),
  surprised('surprised'),
  revised('revised');

  const SurpriseLevel(this.storageKey);
  final String storageKey;

  static SurpriseLevel? fromStorageKey(String? value) {
    if (value == null || value.trim().isEmpty) {
      return null;
    }
    for (final item in SurpriseLevel.values) {
      if (item.storageKey == value) {
        return item;
      }
    }
    return null;
  }
}

/// A unit of reading bound by an explicit pre-reading question contract.
class Chapter {
  const Chapter({
    required this.id,
    required this.sourceId,
    required this.sourceTitle,
    required this.title,
    required this.body,
    required this.status,
    required this.preQuestion,
    this.preGuess,
    required this.confidenceBefore,
    this.surpriseLevel,
    required this.createdAt,
    required this.updatedAt,
    this.contentMode = ChapterContentMode.markdown,
    this.pageStart,
    this.pageEnd,
  });

  final String id;
  final String sourceId;
  final String sourceTitle;
  final String title;
  final String body;
  final ChapterStatus status;
  final String preQuestion;
  final String? preGuess;
  final int confidenceBefore;
  final SurpriseLevel? surpriseLevel;
  final DateTime createdAt;
  final DateTime updatedAt;
  final ChapterContentMode contentMode;
  final int? pageStart;
  final int? pageEnd;

  bool get isPdfRange => contentMode == ChapterContentMode.pdfRange;

  bool get hasContractQuestion => preQuestion.trim().isNotEmpty;

  Chapter copyWith({
    String? id,
    String? sourceId,
    String? sourceTitle,
    String? title,
    String? body,
    ChapterStatus? status,
    String? preQuestion,
    String? preGuess,
    bool clearPreGuess = false,
    int? confidenceBefore,
    SurpriseLevel? surpriseLevel,
    bool clearSurpriseLevel = false,
    DateTime? createdAt,
    DateTime? updatedAt,
    ChapterContentMode? contentMode,
    int? pageStart,
    int? pageEnd,
    bool clearPageRange = false,
  }) {
    return Chapter(
      id: id ?? this.id,
      sourceId: sourceId ?? this.sourceId,
      sourceTitle: sourceTitle ?? this.sourceTitle,
      title: title ?? this.title,
      body: body ?? this.body,
      status: status ?? this.status,
      preQuestion: preQuestion ?? this.preQuestion,
      preGuess: clearPreGuess ? null : (preGuess ?? this.preGuess),
      confidenceBefore: confidenceBefore ?? this.confidenceBefore,
      surpriseLevel:
          clearSurpriseLevel ? null : (surpriseLevel ?? this.surpriseLevel),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      contentMode: contentMode ?? this.contentMode,
      pageStart: clearPageRange ? null : (pageStart ?? this.pageStart),
      pageEnd: clearPageRange ? null : (pageEnd ?? this.pageEnd),
    );
  }
}
