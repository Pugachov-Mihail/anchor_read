import 'dart:math' as math;

import '../entities/review_card.dart';

/// Pure SM-2 spaced repetition scheduler producing 1 -> 3 -> ~7+ day intervals.
///
/// Interval formulas by repetition count and [ReviewQuality]:
/// - First successful recall (`repetitions == 0`):
///   - [ReviewQuality.again]: resets `repetitions = 0`, `intervalDays = 1`, `EF = max(1.3, EF - 0.20)`.
///   - [ReviewQuality.hard]:  `repetitions = 1`, `intervalDays = 1`, `EF = max(1.3, EF - 0.15)`.
///   - [ReviewQuality.good]:  `repetitions = 1`, `intervalDays = 1`, `EF = EF`.
///   - [ReviewQuality.easy]:  `repetitions = 1`, `intervalDays = 4`, `EF = max(1.3, EF + 0.15)`.
/// - Second successful recall (`repetitions == 1`):
///   - [ReviewQuality.again]: resets `repetitions = 0`, `intervalDays = 1`, `EF = max(1.3, EF - 0.20)`.
///   - [ReviewQuality.hard]:  `repetitions = 2`, `intervalDays = 2`, `EF = max(1.3, EF - 0.15)`.
///   - [ReviewQuality.good]:  `repetitions = 2`, `intervalDays = 3`, `EF = EF`.
///   - [ReviewQuality.easy]:  `repetitions = 2`, `intervalDays = 6`, `EF = max(1.3, EF + 0.15)`.
/// - Subsequent recalls (`repetitions >= 2`):
///   - [ReviewQuality.again]: resets `repetitions = 0`, `intervalDays = 1`, `EF = max(1.3, EF - 0.20)`.
///   - [ReviewQuality.hard]:  `repetitions += 1`, `intervalDays = max(prev + 1, round(prev * 1.2))`, `EF = max(1.3, EF - 0.15)`.
///   - [ReviewQuality.good]:  `repetitions += 1`, `intervalDays = max(prev + 1, round(prev * EF))`, `EF = EF`.
///   - [ReviewQuality.easy]:  `repetitions += 1`, `intervalDays = max(prev + 2, round(prev * EF * 1.3))`, `EF = max(1.3, EF + 0.15)`.
class Sm2Scheduler {
  const Sm2Scheduler();

  static const double minEaseFactor = 1.3;
  static const double defaultEaseFactor = 2.5;

  ReviewCard schedule({
    required ReviewCard card,
    required ReviewQuality quality,
    required DateTime now,
    String? errorNote,
  }) {
    final baseDate = DateTime.utc(now.year, now.month, now.day);
    final currentEf = math.max(minEaseFactor, card.easeFactor);

    late final int nextRepetitions;
    late final int nextIntervalDays;
    late final double nextEf;

    switch (quality) {
      case ReviewQuality.again:
        nextRepetitions = 0;
        nextIntervalDays = 1;
        nextEf = math.max(minEaseFactor, currentEf - 0.20);
      case ReviewQuality.hard:
        nextEf = math.max(minEaseFactor, currentEf - 0.15);
        if (card.repetitions == 0) {
          nextIntervalDays = 1;
        } else if (card.repetitions == 1) {
          nextIntervalDays = 2;
        } else {
          nextIntervalDays = math.max(
            card.intervalDays + 1,
            (card.intervalDays * 1.2).round(),
          );
        }
        nextRepetitions = card.repetitions + 1;
      case ReviewQuality.good:
        // Standard SM-2 delta for quality q=4: 0.1 - (5-4)*(0.08 + (5-4)*0.02) = 0.0
        nextEf = currentEf;
        if (card.repetitions == 0) {
          nextIntervalDays = 1;
        } else if (card.repetitions == 1) {
          nextIntervalDays = 3;
        } else {
          nextIntervalDays = math.max(
            card.intervalDays + 1,
            (card.intervalDays * nextEf).round(),
          );
        }
        nextRepetitions = card.repetitions + 1;
      case ReviewQuality.easy:
        nextEf = math.max(minEaseFactor, currentEf + 0.15);
        if (card.repetitions == 0) {
          nextIntervalDays = 4;
        } else if (card.repetitions == 1) {
          nextIntervalDays = 6;
        } else {
          nextIntervalDays = math.max(
            card.intervalDays + 2,
            (card.intervalDays * nextEf * 1.3).round(),
          );
        }
        nextRepetitions = card.repetitions + 1;
    }

    final roundedEf = double.parse(nextEf.toStringAsFixed(2));
    return card.copyWith(
      repetitions: nextRepetitions,
      intervalDays: nextIntervalDays,
      easeFactor: roundedEf,
      nextDueAt: baseDate.add(Duration(days: nextIntervalDays)),
      lastErrorNote: errorNote?.trim().isNotEmpty == true
          ? errorNote!.trim()
          : card.lastErrorNote,
    );
  }
}
