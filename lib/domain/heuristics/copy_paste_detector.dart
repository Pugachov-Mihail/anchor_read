import '../entities/capture.dart';
import 'ru_en_normalizer.dart';

/// Character range in the original reflection text flagged as copied phrasing.
class OverlapSpan {
  const OverlapSpan({
    required this.start,
    required this.end,
    required this.matchedText,
  });

  final int start;
  final int end;
  final String matchedText;
}

/// Result of comparing a chapter reflection against saved captures.
class CopyPasteResult {
  const CopyPasteResult({
    required this.overlapRatio,
    required this.matchedSpans,
    required this.threshold,
  });

  final double overlapRatio;
  final List<OverlapSpan> matchedSpans;
  final double threshold;

  bool get isOverThreshold =>
      matchedSpans.isNotEmpty && overlapRatio >= threshold;

  String? get warningMessage => isOverThreshold
      ? 'Похоже, часть вывода перенесена близко к тексту — попробуйте переформулировать своими словами.'
      : null;
}

/// Pure-Dart n-gram overlap detector between user reflection and chapter captures.
class CopyPasteDetector {
  const CopyPasteDetector();

  static const double defaultThreshold = 0.45;

  CopyPasteResult analyze({
    required String reflectionText,
    required List<Capture> captures,
    double threshold = defaultThreshold,
  }) {
    if (reflectionText.trim().isEmpty || captures.isEmpty) {
      return CopyPasteResult(
        overlapRatio: 0.0,
        matchedSpans: const [],
        threshold: threshold,
      );
    }

    final userTokens = RuEnNormalizer.tokenizeWithSpans(
      reflectionText,
      removeStopwords: true,
    );
    if (userTokens.isEmpty) {
      return CopyPasteResult(
        overlapRatio: 0.0,
        matchedSpans: const [],
        threshold: threshold,
      );
    }

    final captureUnigrams = <String>{};
    final captureBigrams = <String>{};
    final captureTrigrams = <String>{};

    for (final capture in captures) {
      final tokens = RuEnNormalizer.tokenizeWithSpans(
        capture.text,
        removeStopwords: true,
      );
      for (var i = 0; i < tokens.length; i++) {
        captureUnigrams.add(tokens[i].stem);
        if (i + 1 < tokens.length) {
          captureBigrams.add('${tokens[i].stem}\u0000${tokens[i + 1].stem}');
        }
        if (i + 2 < tokens.length) {
          captureTrigrams.add(
            '${tokens[i].stem}\u0000${tokens[i + 1].stem}\u0000${tokens[i + 2].stem}',
          );
        }
      }
    }

    if (captureUnigrams.isEmpty) {
      return CopyPasteResult(
        overlapRatio: 0.0,
        matchedSpans: const [],
        threshold: threshold,
      );
    }

    final matchedTokenFlags = List<bool>.filled(userTokens.length, false);

    if (userTokens.length == 1) {
      if (captureUnigrams.contains(userTokens.first.stem)) {
        matchedTokenFlags[0] = true;
      }
    } else {
      for (var i = 0; i + 2 < userTokens.length; i++) {
        final trigram =
            '${userTokens[i].stem}\u0000${userTokens[i + 1].stem}\u0000${userTokens[i + 2].stem}';
        if (captureTrigrams.contains(trigram)) {
          matchedTokenFlags[i] = true;
          matchedTokenFlags[i + 1] = true;
          matchedTokenFlags[i + 2] = true;
        }
      }
      for (var i = 0; i + 1 < userTokens.length; i++) {
        final bigram = '${userTokens[i].stem}\u0000${userTokens[i + 1].stem}';
        if (captureBigrams.contains(bigram)) {
          matchedTokenFlags[i] = true;
          matchedTokenFlags[i + 1] = true;
        }
      }
    }

    final matchedCount = matchedTokenFlags.where((flag) => flag).length;
    final overlapRatio = (matchedCount / userTokens.length).clamp(0.0, 1.0);

    final spans = _buildContiguousSpans(
      reflectionText: reflectionText,
      userTokens: userTokens,
      matchedTokenFlags: matchedTokenFlags,
    );

    return CopyPasteResult(
      overlapRatio: overlapRatio,
      matchedSpans: spans,
      threshold: threshold,
    );
  }

  List<OverlapSpan> _buildContiguousSpans({
    required String reflectionText,
    required List<NormalizedToken> userTokens,
    required List<bool> matchedTokenFlags,
  }) {
    final spans = <OverlapSpan>[];
    final textLength = reflectionText.length;
    var index = 0;
    while (index < userTokens.length) {
      if (!matchedTokenFlags[index]) {
        index++;
        continue;
      }
      final runStartIndex = index;
      while (index + 1 < userTokens.length && matchedTokenFlags[index + 1]) {
        index++;
      }
      final start = userTokens[runStartIndex].start.clamp(0, textLength);
      final end = userTokens[index].end.clamp(start, textLength);
      if (end > start) {
        spans.add(
          OverlapSpan(
            start: start,
            end: end,
            matchedText: reflectionText.substring(start, end),
          ),
        );
      }
      index++;
    }
    return spans;
  }
}
