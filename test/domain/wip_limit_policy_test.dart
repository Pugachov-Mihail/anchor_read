import 'package:anchor_read/domain/entities/capture.dart';
import 'package:anchor_read/domain/heuristics/wip_limit_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const policy = WipLimitPolicy();

  Capture makeCapture(int idx, CaptureStatus status) {
    return Capture(
      id: 'cap-$idx',
      chapterId: 'ch-1',
      kind: CaptureKind.quote,
      text: 'Фрагмент $idx',
      marginCue: 'Крючок $idx',
      status: status,
      createdAt: DateTime.utc(2026, 12, 1).add(Duration(minutes: idx)),
    );
  }

  group('WipLimitPolicy', () {
    test('warns when inbox captures reach WIP limit and suggests oldest 3', () {
      final captures = [
        for (var i = 1; i <= 7; i++) makeCapture(i, CaptureStatus.inbox),
        makeCapture(8, CaptureStatus.distilled),
        makeCapture(9, CaptureStatus.dropped),
      ];

      final status = policy.evaluate(allCaptures: captures, wipLimit: 7);
      expect(status.inboxCount, 7);
      expect(status.isLimitReached, isTrue);
      expect(status.warningMessage, isNotNull);
      expect(
        status.oldestInboxCaptures.map((c) => c.id),
        ['cap-1', 'cap-2', 'cap-3'],
      );
    });

    test('does not warn below threshold', () {
      final captures = [
        for (var i = 1; i <= 6; i++) makeCapture(i, CaptureStatus.inbox),
        makeCapture(7, CaptureStatus.distilled),
      ];

      final status = policy.evaluate(allCaptures: captures, wipLimit: 7);
      expect(status.inboxCount, 6);
      expect(status.isLimitReached, isFalse);
      expect(status.warningMessage, isNull);
    });
  });
}
