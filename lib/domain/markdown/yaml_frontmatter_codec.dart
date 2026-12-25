import 'dart:convert';

import 'package:yaml/yaml.dart';

/// Parsed result of a Markdown document containing optional YAML frontmatter.
class ParsedFrontmatterDocument {
  const ParsedFrontmatterDocument({
    required this.frontmatter,
    required this.body,
  });

  final Map<String, Object?> frontmatter;
  final String body;
}

/// Safe YAML frontmatter encoder and strict typed parser built on `package:yaml`.
class YamlFrontmatterCodec {
  const YamlFrontmatterCodec._();

  /// Normalizes Windows CRLF/CR line endings to LF.
  static String normalizeLineEndings(String input) {
    return input.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  }

  /// Encodes a JSON-style double-quoted YAML string scalar, preserving
  /// Cyrillic, colons, quotes, hashes, brackets, and line breaks losslessly.
  static String encodeScalar(String value) {
    return jsonEncode(normalizeLineEndings(value));
  }

  /// Decodes a JSON-style double-quoted string or trims a plain scalar.
  static String decodeScalar(String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('"') && trimmed.endsWith('"') && trimmed.length >= 2) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is String) {
          return normalizeLineEndings(decoded);
        }
      } on FormatException {
        // Fall through to manual unquoting if externally edited.
      }
      return trimmed.substring(1, trimmed.length - 1);
    }
    return normalizeLineEndings(trimmed);
  }

  /// Splits normalized Markdown into frontmatter map and body text.
  static ParsedFrontmatterDocument parse(String rawMarkdown) {
    final normalized = normalizeLineEndings(rawMarkdown);
    if (!normalized.startsWith('---\n')) {
      return ParsedFrontmatterDocument(
        frontmatter: const {},
        body: normalized,
      );
    }

    final closingIndex = normalized.indexOf('\n---\n', 4);
    final eofClosingIndex = normalized.endsWith('\n---')
        ? normalized.length - 4
        : -1;

    final int yamlEnd;
    final int bodyStart;
    if (closingIndex != -1) {
      yamlEnd = closingIndex;
      bodyStart = closingIndex + 5;
    } else if (eofClosingIndex >= 4) {
      yamlEnd = eofClosingIndex;
      bodyStart = normalized.length;
    } else {
      return ParsedFrontmatterDocument(
        frontmatter: const {},
        body: normalized,
      );
    }

    final yamlSource = normalized.substring(4, yamlEnd);
    final body = bodyStart <= normalized.length
        ? normalized.substring(bodyStart)
        : '';

    final dynamic loaded;
    try {
      loaded = loadYaml(yamlSource);
    } on YamlException catch (error) {
      throw FormatException('Invalid YAML frontmatter: ${error.message}');
    }
    if (loaded is! YamlMap) {
      return ParsedFrontmatterDocument(
        frontmatter: const {},
        body: body,
      );
    }

    return ParsedFrontmatterDocument(
      frontmatter: _convertMap(loaded),
      body: body,
    );
  }

  /// Serializes [frontmatter] and [body] into a UTF-8 LF Markdown document.
  static String format(
    Map<String, Object?> frontmatter,
    String body,
  ) {
    final buffer = StringBuffer()..writeln('---');
    for (final entry in frontmatter.entries) {
      _writeEntry(buffer, entry.key, entry.value, indent: 0);
    }
    buffer.writeln('---');
    final normalizedBody = normalizeLineEndings(body);
    if (normalizedBody.isNotEmpty) {
      buffer.writeln();
      buffer.write(normalizedBody);
      if (!normalizedBody.endsWith('\n')) {
        buffer.writeln();
      }
    }
    return buffer.toString();
  }

  static void _writeEntry(
    StringBuffer buffer,
    String key,
    Object? value, {
    required int indent,
  }) {
    final pad = ' ' * indent;
    if (value == null) {
      buffer.writeln('$pad$key: null');
      return;
    }
    if (value is bool || value is int || value is double) {
      buffer.writeln('$pad$key: $value');
      return;
    }
    if (value is String) {
      buffer.writeln('$pad$key: ${encodeScalar(value)}');
      return;
    }
    if (value is List) {
      if (value.isEmpty) {
        buffer.writeln('$pad$key: []');
        return;
      }
      buffer.writeln('$pad$key:');
      for (final item in value) {
        if (item is Map<String, Object?>) {
          _writeListMapItem(buffer, item, indent: indent + 2);
        } else {
          buffer.writeln('$pad  - ${_formatInlineValue(item)}');
        }
      }
      return;
    }
    if (value is Map<String, Object?>) {
      if (value.isEmpty) {
        buffer.writeln('$pad$key: {}');
        return;
      }
      buffer.writeln('$pad$key:');
      for (final nested in value.entries) {
        _writeEntry(buffer, nested.key, nested.value, indent: indent + 2);
      }
      return;
    }
    buffer.writeln('$pad$key: ${encodeScalar(value.toString())}');
  }

  static void _writeListMapItem(
    StringBuffer buffer,
    Map<String, Object?> item, {
    required int indent,
  }) {
    final pad = ' ' * indent;
    if (item.isEmpty) {
      buffer.writeln('$pad- {}');
      return;
    }
    var isFirst = true;
    for (final entry in item.entries) {
      if (isFirst) {
        buffer.writeln(
          '$pad- ${entry.key}: ${_formatInlineValue(entry.value)}',
        );
        isFirst = false;
      } else {
        _writeEntry(buffer, entry.key, entry.value, indent: indent + 2);
      }
    }
  }

  static String _formatInlineValue(Object? value) {
    if (value == null) {
      return 'null';
    }
    if (value is bool || value is int || value is double) {
      return value.toString();
    }
    return encodeScalar(value.toString());
  }

  static Map<String, Object?> _convertMap(YamlMap map) {
    final result = <String, Object?>{};
    for (final entry in map.entries) {
      result[entry.key.toString()] = _convertNode(entry.value);
    }
    return result;
  }

  static Object? _convertNode(Object? node) {
    if (node is YamlMap) {
      return _convertMap(node);
    }
    if (node is YamlList) {
      return node.map(_convertNode).toList(growable: false);
    }
    if (node is String) {
      return normalizeLineEndings(node);
    }
    if (node is int || node is double || node is bool || node == null) {
      return node;
    }
    return node.toString();
  }

  static String? readNullableString(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value == null) {
      return null;
    }
    if (value is String) {
      return value;
    }
    return value.toString();
  }

  static String readString(
    Map<String, Object?> map,
    String key, {
    String fallback = '',
  }) {
    return readNullableString(map, key) ?? fallback;
  }

  static int? readNullableInt(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    if (value is String) {
      return int.tryParse(value.trim());
    }
    return null;
  }

  static double? readNullableDouble(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is double) {
      return value;
    }
    if (value is num) {
      return value.toDouble();
    }
    if (value is String) {
      return double.tryParse(value.trim());
    }
    return null;
  }

  static bool readBool(
    Map<String, Object?> map,
    String key, {
    bool fallback = false,
  }) {
    final value = map[key];
    if (value is bool) {
      return value;
    }
    if (value is String) {
      final lower = value.trim().toLowerCase();
      if (lower == 'true') return true;
      if (lower == 'false') return false;
    }
    return fallback;
  }

  static List<String> readStringList(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is List) {
      return value
          .where((item) => item != null)
          .map((item) => item.toString())
          .toList(growable: false);
    }
    return const [];
  }

  static List<Map<String, Object?>> readMapList(
    Map<String, Object?> map,
    String key,
  ) {
    final value = map[key];
    if (value is List) {
      return value.whereType<Map<String, Object?>>().toList(growable: false);
    }
    return const [];
  }
}
