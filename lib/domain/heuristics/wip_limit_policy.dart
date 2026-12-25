import '../entities/capture.dart';

/// Assessment of current inbox load relative to the configured soft WIP limit.
class WipLimitStatus {
  const WipLimitStatus({
    required this.inboxCount,
    required this.wipLimit,
    required this.oldestInboxCaptures,
  });

  final int inboxCount;
  final int wipLimit;
  final List<Capture> oldestInboxCaptures;

  bool get isLimitReached => inboxCount >= wipLimit;

  String? get warningMessage => isLimitReached
      ? 'В Инбоксе уже $inboxCount/$wipLimit неразобранных зацепок. Осмыслите или отбросьте 1–2 старых фрагмента перед следующим захватом.'
      : null;
}

/// Evaluates the soft WIP cap for unprocessed inbox captures.
class WipLimitPolicy {
  const WipLimitPolicy();

  static const int defaultLimit = 7;

  WipLimitStatus evaluate({
    required List<Capture> allCaptures,
    int wipLimit = defaultLimit,
  }) {
    final inboxCaptures = allCaptures
        .where((capture) => capture.status == CaptureStatus.inbox)
        .toList(growable: false)
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    return WipLimitStatus(
      inboxCount: inboxCaptures.length,
      wipLimit: wipLimit,
      oldestInboxCaptures: inboxCaptures.take(3).toList(growable: false),
    );
  }
}
