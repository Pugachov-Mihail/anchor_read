/// Domain entity type for either endpoint of an [EntityLink].
enum LinkEndpointType {
  source('source'),
  chapter('chapter'),
  capture('capture'),
  abstraction('abstraction');

  const LinkEndpointType(this.storageKey);
  final String storageKey;

  static LinkEndpointType fromStorageKey(String? value) {
    return LinkEndpointType.values.firstWhere(
      (item) => item.storageKey == value,
      orElse: () => LinkEndpointType.abstraction,
    );
  }
}

/// Typed semantic relation between two knowledge items.
enum LinkRelation {
  example('example'),
  supports('supports'),
  contradicts('contradicts'),
  boundary('boundary'),
  analogy('analogy');

  const LinkRelation(this.storageKey);
  final String storageKey;

  static LinkRelation fromStorageKey(String? value) {
    return LinkRelation.values.firstWhere(
      (item) => item.storageKey == value,
      orElse: () => LinkRelation.supports,
    );
  }
}

/// Explicit typed connection between captures, chapters, sources, and abstractions.
///
/// Single-owner persistence rule: outgoing links are stored in the Markdown
/// file of their `from` entity (`capture` links are owned by their parent chapter).
class EntityLink {
  const EntityLink({
    required this.id,
    required this.fromType,
    required this.fromId,
    required this.toType,
    required this.toId,
    required this.relation,
    this.whyNote,
    this.antiAnalogy,
    required this.createdAt,
  });

  final String id;
  final LinkEndpointType fromType;
  final String fromId;
  final LinkEndpointType toType;
  final String toId;
  final LinkRelation relation;
  final String? whyNote;
  final String? antiAnalogy;
  final DateTime createdAt;

  /// Validates mandatory constraints such as requiring `antiAnalogy` for `analogy`.
  bool get isValid {
    if (relation == LinkRelation.analogy) {
      return antiAnalogy != null && antiAnalogy!.trim().isNotEmpty;
    }
    return true;
  }

  EntityLink copyWith({
    String? id,
    LinkEndpointType? fromType,
    String? fromId,
    LinkEndpointType? toType,
    String? toId,
    LinkRelation? relation,
    String? whyNote,
    bool clearWhyNote = false,
    String? antiAnalogy,
    bool clearAntiAnalogy = false,
    DateTime? createdAt,
  }) {
    return EntityLink(
      id: id ?? this.id,
      fromType: fromType ?? this.fromType,
      fromId: fromId ?? this.fromId,
      toType: toType ?? this.toType,
      toId: toId ?? this.toId,
      relation: relation ?? this.relation,
      whyNote: clearWhyNote ? null : (whyNote ?? this.whyNote),
      antiAnalogy: clearAntiAnalogy ? null : (antiAnalogy ?? this.antiAnalogy),
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
