import 'package:anchor_read/domain/entities/review_card.dart';
import 'package:anchor_read/domain/heuristics/sm2_scheduler.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const scheduler = Sm2Scheduler();
  final today = DateTime.utc(2026, 12, 23);

  ReviewCard makeCard({
    int repetitions = 0,
    int intervalDays = 1,
    double easeFactor = 2.5,
  }) {
    return ReviewCard(
      id: 'rev-1',
      targetType: ReviewTargetType.chapter,
      targetId: 'ch-1',
      promptType: ReviewPromptType.chapterQuestion,
      nextDueAt: today,
      intervalDays: intervalDays,
      easeFactor: easeFactor,
      repetitions: repetitions,
    );
  }

  group('Sm2Scheduler', () {
    test('schedules Good path as 1 -> 3 -> ~8 days preserving EF', () {
      final rep1 = scheduler.schedule(
        card: makeCard(),
        quality: ReviewQuality.good,
        now: today,
      );
      expect(rep1.repetitions, 1);
      expect(rep1.intervalDays, 1);
      expect(rep1.easeFactor, 2.5);
      expect(rep1.nextDueAt, DateTime.utc(2026, 12, 24));

      final rep2 = scheduler.schedule(
        card: rep1,
        quality: ReviewQuality.good,
        now: today,
      );
      expect(rep2.repetitions, 2);
      expect(rep2.intervalDays, 3);
      expect(rep2.nextDueAt, DateTime.utc(2026, 12, 26));

      final rep3 = scheduler.schedule(
        card: rep2,
        quality: ReviewQuality.good,
        now: today,
      );
      expect(rep3.repetitions, 3);
      expect(rep3.intervalDays, 8);
      expect(rep3.nextDueAt, DateTime.utc(2026, 12, 31));
    });

    test('Again resets repetitions and interval to 1 day and lowers EF', () {
      final reviewed = scheduler.schedule(
        card: makeCard(repetitions: 3, intervalDays: 12, easeFactor: 2.5),
        quality: ReviewQuality.again,
        now: today,
        errorNote: 'Забыл границу блокировок',
      );

      expect(reviewed.repetitions, 0);
      expect(reviewed.intervalDays, 1);
      expect(reviewed.easeFactor, 2.3);
      expect(reviewed.lastErrorNote, 'Забыл границу блокировок');
      expect(reviewed.nextDueAt, DateTime.utc(2026, 12, 24));
    });

    test('Hard uses shorter intervals and lowers EF without dropping below 1.3', () {
      final rep1 = scheduler.schedule(
        card: makeCard(easeFactor: 1.35),
        quality: ReviewQuality.hard,
        now: today,
      );
      expect(rep1.repetitions, 1);
      expect(rep1.intervalDays, 1);
      expect(rep1.easeFactor, 1.3);

      final rep2 = scheduler.schedule(
        card: rep1,
        quality: ReviewQuality.hard,
        now: today,
      );
      expect(rep2.repetitions, 2);
      expect(rep2.intervalDays, 2);

      final rep3 = scheduler.schedule(
        card: makeCard(repetitions: 2, intervalDays: 5, easeFactor: 2.2),
        quality: ReviewQuality.hard,
        now: today,
      );
      expect(rep3.repetitions, 3);
      expect(rep3.intervalDays, 6);
    });

    test('Easy boosts intervals and increases EF', () {
      final rep1 = scheduler.schedule(
        card: makeCard(),
        quality: ReviewQuality.easy,
        now: today,
      );
      expect(rep1.repetitions, 1);
      expect(rep1.intervalDays, 4);
      expect(rep1.easeFactor, 2.65);

      final rep2 = scheduler.schedule(
        card: rep1,
        quality: ReviewQuality.easy,
        now: today,
      );
      expect(rep2.repetitions, 2);
      expect(rep2.intervalDays, 6);
      expect(rep2.easeFactor, 2.8);

      final rep3 = scheduler.schedule(
        card: rep2,
        quality: ReviewQuality.easy,
        now: today,
      );
      expect(rep3.repetitions, 3);
      expect(rep3.intervalDays, (6 * 2.95 * 1.3).round());
      expect(rep3.easeFactor, 2.95);
    });

    test('normalizes local calendar fields to UTC midnight without post-midnight day shift', () {
      final afterLocalMidnight = DateTime(2026, 12, 23, 0, 30);
      final reviewed = scheduler.schedule(
        card: makeCard(),
        quality: ReviewQuality.good,
        now: afterLocalMidnight,
      );

      expect(reviewed.nextDueAt.isUtc, isTrue);
      expect(reviewed.nextDueAt, DateTime.utc(2026, 12, 24));
      expect(reviewed.isDueOn(DateTime(2026, 12, 23, 23, 59)), isFalse);
      expect(reviewed.isDueOn(DateTime(2026, 12, 24, 0, 30)), isTrue);
    });
  });
}
