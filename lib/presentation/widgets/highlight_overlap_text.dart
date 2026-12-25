import 'package:material_ui/material_ui.dart';

import '../../domain/heuristics/copy_paste_detector.dart';

/// Renders reflection text with highlighted matched spans from [CopyPasteDetector].
class HighlightOverlapText extends StatelessWidget {
  const HighlightOverlapText({
    super.key,
    required this.text,
    required this.spans,
    this.style,
  });

  final String text;
  final List<OverlapSpan> spans;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseStyle = style ?? theme.textTheme.bodyLarge;

    if (text.isEmpty || spans.isEmpty) {
      return SelectableText(text, style: baseStyle);
    }

    final textLength = text.length;
    final merged = _mergeSpans(text, spans);
    if (merged.isEmpty) {
      return SelectableText(text, style: baseStyle);
    }

    final children = <TextSpan>[];
    var cursor = 0;

    for (final span in merged) {
      if (span.start > cursor) {
        children.add(TextSpan(text: text.substring(cursor, span.start)));
      }
      if (span.end > span.start) {
        children.add(
          TextSpan(
            text: text.substring(span.start, span.end),
            style: TextStyle(
              backgroundColor: theme.colorScheme.secondary.withValues(alpha: 0.24),
              decoration: TextDecoration.underline,
              decorationColor: theme.colorScheme.secondary,
            ),
          ),
        );
      }
      cursor = span.end;
    }

    if (cursor < textLength) {
      children.add(TextSpan(text: text.substring(cursor)));
    }

    return SelectableText.rich(
      TextSpan(style: baseStyle, children: children),
    );
  }

  static List<({int start, int end})> _mergeSpans(
    String text,
    List<OverlapSpan> spans,
  ) {
    final normalized = <({int start, int end})>[];
    final len = text.length;

    for (final raw in spans) {
      var start = raw.start.clamp(0, len);
      var end = raw.end.clamp(0, len);
      if (start < len && _isLowSurrogate(text.codeUnitAt(start))) {
        start = start > 0 ? start - 1 : start + 1;
      }
      if (end > 0 && end < len && _isLowSurrogate(text.codeUnitAt(end))) {
        end = end + 1 <= len ? end + 1 : end - 1;
      }
      if (end > start) {
        normalized.add((start: start, end: end));
      }
    }

    if (normalized.isEmpty) {
      return const [];
    }

    normalized.sort((a, b) {
      final byStart = a.start.compareTo(b.start);
      return byStart != 0 ? byStart : a.end.compareTo(b.end);
    });

    final merged = <({int start, int end})>[normalized.first];
    for (var i = 1; i < normalized.length; i++) {
      final prev = merged.last;
      final next = normalized[i];
      if (next.start <= prev.end) {
        merged[merged.length - 1] = (
          start: prev.start,
          end: next.end > prev.end ? next.end : prev.end,
        );
      } else {
        merged.add(next);
      }
    }
    return merged;
  }

  static bool _isLowSurrogate(int codeUnit) =>
      codeUnit >= 0xDC00 && codeUnit <= 0xDFFF;
}
