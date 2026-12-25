import '../entities/capture.dart';
import '../entities/reflection.dart';
import 'ru_en_normalizer.dart';

/// Outcome of verifying whether a reflection uses saved definitions without concrete examples.
class JargonCheckResult {
  const JargonCheckResult({
    required this.detectedTerms,
    required this.hasJargonBias,
    this.hintMessage,
  });

  final List<String> detectedTerms;
  final bool hasJargonBias;
  final String? hintMessage;
}

/// Checks whether a reflection leans on saved definitions without a concrete example.
class JargonCheck {
  const JargonCheck();

  static final RegExp _definitionSplitRegex = RegExp(r'\s+(?:—|-|:|это)\s+');
  static final RegExp _acronymRegex = RegExp(r'\b[A-ZА-ЯЁ]{2,10}\b');

  JargonCheckResult evaluate({
    required Reflection reflection,
    required List<Capture> chapterAndSourceCaptures,
  }) {
    final definitions = chapterAndSourceCaptures
        .where((capture) => capture.kind == CaptureKind.definition)
        .toList(growable: false);
    if (definitions.isEmpty || reflection.userText.trim().isEmpty) {
      return const JargonCheckResult(
        detectedTerms: [],
        hasJargonBias: false,
      );
    }

    final reflectionStems =
        RuEnNormalizer.normalizeTokens(reflection.userText).toSet();
    if (reflectionStems.isEmpty) {
      return const JargonCheckResult(
        detectedTerms: [],
        hasJargonBias: false,
      );
    }

    final candidateTerms = <String, String>{};
    for (final def in definitions) {
      for (final term in _extractCandidateTerms(def)) {
        final stems = RuEnNormalizer.normalizeTokens(term);
        if (stems.isEmpty) {
          continue;
        }
        final matched = stems.length == 1
            ? reflectionStems.contains(stems.first)
            : stems.every(reflectionStems.contains);
        if (matched) {
          candidateTerms[stems.join(' ')] = term;
        }
      }
    }

    final detected = candidateTerms.values.toList(growable: false);
    final missingExample =
        !reflection.hasOwnExample || reflection.exampleNote.trim().isEmpty;
    final hasBias = detected.isNotEmpty && missingExample;

    return JargonCheckResult(
      detectedTerms: detected,
      hasJargonBias: hasBias,
      hintMessage: hasBias
          ? 'Вывод опирается на сохранённые термины (${detected.join(', ')}), но не содержит вашего примера. Добавьте живой пример, чтобы карточка могла вырасти до «Устойчивой».'
          : null,
    );
  }

  List<String> _extractCandidateTerms(Capture definition) {
    final results = <String>[];
    final text = definition.text.trim();
    final splitMatch = _definitionSplitRegex.firstMatch(text);
    if (splitMatch != null) {
      final head = text.substring(0, splitMatch.start).trim();
      if (head.isNotEmpty && head.split(RegExp(r'\s+')).length <= 4) {
        results.add(head);
      }
    }

    for (final match in _acronymRegex.allMatches(text)) {
      final acronym = match.group(0)!;
      if (acronym.length >= 2) {
        results.add(acronym);
      }
    }

    final cue = definition.marginCue.trim();
    for (final match in _acronymRegex.allMatches(cue)) {
      final acronym = match.group(0)!;
      if (acronym.length >= 2) {
        results.add(acronym);
      }
    }

    return results;
  }
}
