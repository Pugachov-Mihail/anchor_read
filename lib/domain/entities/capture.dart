/// Maximum length allowed for a capture's margin cue.
const int maxMarginCueLength = 120;

/// Allowed kinds of constrained capture during reading.
enum CaptureKind {
  quote('quote'),
  definition('definition');

  const CaptureKind(this.storageKey);
  final String storageKey;

  static CaptureKind fromStorageKey(String? value) {
    return CaptureKind.values.firstWhere(
      (item) => item.storageKey == value,
      orElse: () => CaptureKind.quote,
    );
  }
}

/// Processing state of a captured quote or definition.
enum CaptureStatus {
  inbox('inbox'),
  distilled('distilled'),
  dropped('dropped');

  const CaptureStatus(this.storageKey);
  final String storageKey;

  static CaptureStatus fromStorageKey(String? value) {
    return CaptureStatus.values.firstWhere(
      (item) => item.storageKey == value,
      orElse: () => CaptureStatus.inbox,
    );
  }
}

/// A constrained excerpt (quote or definition) paired with a short margin cue.
class Capture {
  const Capture({
    required this.id,
    required this.chapterId,
    required this.kind,
    required this.text,
    required this.marginCue,
    required this.status,
    this.abstractionId,
    required this.createdAt,
    this.pageNumber,
    this.printedPage,
  });

  final String id;
  final String chapterId;
  final CaptureKind kind;
  final String text;
  final String marginCue;
  final CaptureStatus status;
  final String? abstractionId;
  final DateTime createdAt;
  final int? pageNumber;
  final int? printedPage;

  Capture copyWith({
    String? id,
    String? chapterId,
    CaptureKind? kind,
    String? text,
    String? marginCue,
    CaptureStatus? status,
    String? abstractionId,
    bool clearAbstractionId = false,
    DateTime? createdAt,
    int? pageNumber,
    int? printedPage,
    bool clearPageInfo = false,
  }) {
    return Capture(
      id: id ?? this.id,
      chapterId: chapterId ?? this.chapterId,
      kind: kind ?? this.kind,
      text: text ?? this.text,
      marginCue: marginCue ?? this.marginCue,
      status: status ?? this.status,
      abstractionId:
          clearAbstractionId ? null : (abstractionId ?? this.abstractionId),
      createdAt: createdAt ?? this.createdAt,
      pageNumber: clearPageInfo ? null : (pageNumber ?? this.pageNumber),
      printedPage: clearPageInfo ? null : (printedPage ?? this.printedPage),
    );
  }
}
