import '../entities/abstraction.dart';
import '../entities/capture.dart';
import '../entities/chapter.dart';
import '../entities/entity_link.dart';
import '../entities/reflection.dart';
import '../entities/review_card.dart';
import '../entities/source.dart';
import 'slug_generator.dart';
import 'yaml_frontmatter_codec.dart';

/// Parsed components extracted from a single chapter Markdown file.
class ParsedChapterFile {
  const ParsedChapterFile({
    required this.chapter,
    required this.captures,
    required this.outgoingLinks,
    this.reflection,
    this.reviewCard,
    this.warnings = const [],
  });

  final Chapter chapter;
  final List<Capture> captures;
  final List<EntityLink> outgoingLinks;
  final Reflection? reflection;
  final ReviewCard? reviewCard;
  final List<String> warnings;
}

/// Parsed components extracted from a single abstraction Markdown file.
class ParsedAbstractionFile {
  const ParsedAbstractionFile({
    required this.abstraction,
    required this.outgoingLinks,
    this.reviewCard,
    this.warnings = const [],
  });

  final Abstraction abstraction;
  final List<EntityLink> outgoingLinks;
  final ReviewCard? reviewCard;
  final List<String> warnings;
}

/// Parsed components extracted from a single source Markdown file.
class ParsedSourceFile {
  const ParsedSourceFile({
    required this.source,
    required this.outgoingLinks,
    this.warnings = const [],
  });

  final Source source;
  final List<EntityLink> outgoingLinks;
  final List<String> warnings;
}

/// Serializes and parses AnchorRead domain files as Obsidian-compatible
/// Markdown + YAML frontmatter documents.
class VaultMarkdownCodec {
  const VaultMarkdownCodec._();

  static const String bodyStartMarker = '<!-- anchorread:body:start -->';
  static const String reflectionStartMarker =
      '<!-- anchorread:section:reflection:start -->';
  static const String reflectionEndMarker =
      '<!-- anchorread:section:reflection:end -->';
  static const String summaryStartMarker =
      '<!-- anchorread:section:summary:start -->';
  static const String summaryEndMarker =
      '<!-- anchorread:section:summary:end -->';
  static const String boundariesStartMarker =
      '<!-- anchorread:section:boundaries:start -->';
  static const String boundariesEndMarker =
      '<!-- anchorread:section:boundaries:end -->';

  static const Set<String> _chapterSystemHeadings = {
    'Зацепки',
    'Вывод своими словами',
    'Чек-лист самопроверки',
    'Текст главы',
  };

  static const Set<String> _abstractionSystemHeadings = {
    'Суть своими словами',
    'Границы применимости',
    'Связи',
  };

  static String sourceRelativePath(Source source) {
    return 'sources/${SlugGenerator.fileSlug(source.title, source.id)}.md';
  }

  static String chapterRelativePath({
    required Chapter chapter,
    required String sourceTitle,
  }) {
    final srcSlug = SlugGenerator.slugify(sourceTitle, maxLength: 28);
    final chSlug = SlugGenerator.fileSlug(chapter.title, chapter.id);
    return 'chapters/${srcSlug}__$chSlug.md';
  }

  static String managedPdfRelativePath(Source source) {
    return 'assets/pdf/${SlugGenerator.fileSlug(source.title, source.id)}.pdf';
  }

  static String abstractionRelativePath(Abstraction abstraction) {
    return 'abstractions/${SlugGenerator.fileSlug(abstraction.title, abstraction.id)}.md';
  }

  /// Strips Obsidian `[[...]]` delimiters when matching linked titles.
  static String stripWikiBrackets(String value) {
    final trimmed = value.trim();
    if (trimmed.startsWith('[[') &&
        trimmed.endsWith(']]') &&
        trimmed.length >= 4) {
      return trimmed.substring(2, trimmed.length - 2).trim();
    }
    return trimmed;
  }

  static String toWikiLink(String title) {
    final clean = stripWikiBrackets(title);
    return '[[$clean]]';
  }

  static String encodeSource({
    required Source source,
    List<EntityLink> outgoingLinks = const [],
  }) {
    final frontmatter = <String, Object?>{
      'id': source.id,
      'title': source.title,
      if (source.author != null && source.author!.trim().isNotEmpty)
        'author': source.author!.trim(),
      'created_at': source.createdAt.toUtc().toIso8601String(),
      if (source.pdfStorage != null)
        'pdf_storage': source.pdfStorage!.storageKey,
      if (source.pdfPath != null && source.pdfPath!.trim().isNotEmpty)
        'pdf_path': source.pdfPath!.trim(),
      if (source.pdfSha256 != null && source.pdfSha256!.trim().isNotEmpty)
        'pdf_sha256': source.pdfSha256!.trim(),
      if (source.pdfPageCount != null) 'pdf_page_count': source.pdfPageCount,
      if (source.pdfPageOffset != 0 || source.hasPdf)
        'pdf_page_offset': source.pdfPageOffset,
      if (outgoingLinks.isNotEmpty)
        'links': outgoingLinks.map(_linkToMap).toList(growable: false),
    };

    final body = StringBuffer()..writeln('# ${source.title}');
    if (source.author != null && source.author!.trim().isNotEmpty) {
      body
        ..writeln()
        ..writeln('Автор: ${source.author!.trim()}');
    }
    if (source.pdfStorage == PdfStorageMode.managed &&
        source.pdfPath != null &&
        source.pdfPath!.trim().isNotEmpty) {
      body
        ..writeln()
        ..writeln('PDF-вложение: [[${source.pdfPath!.trim()}]]');
    }
    body
      ..writeln()
      ..writeln('Источник знаний AnchorRead.');
    return YamlFrontmatterCodec.format(frontmatter, body.toString());
  }

  static ParsedSourceFile parseSource(String rawMarkdown) {
    final doc = YamlFrontmatterCodec.parse(rawMarkdown);
    final fm = doc.frontmatter;
    final warnings = <String>[];
    final id = YamlFrontmatterCodec.readString(fm, 'id').trim();
    if (id.isEmpty) {
      throw const FormatException('Отсутствует обязательное поле id.');
    }
    final title = YamlFrontmatterCodec.readString(fm, 'title');
    final author = YamlFrontmatterCodec.readNullableString(fm, 'author');
    final createdAt = _parseDateTime(
      YamlFrontmatterCodec.readNullableString(fm, 'created_at'),
      fieldName: 'created_at',
      warnings: warnings,
    );
    final pdfStorage = PdfStorageMode.fromStorageKey(
      YamlFrontmatterCodec.readNullableString(fm, 'pdf_storage'),
    );
    final pdfPath = YamlFrontmatterCodec.readNullableString(fm, 'pdf_path');
    final pdfSha256 = YamlFrontmatterCodec.readNullableString(fm, 'pdf_sha256');
    final pdfPageCount =
        YamlFrontmatterCodec.readNullableInt(fm, 'pdf_page_count');
    final pdfPageOffset =
        YamlFrontmatterCodec.readNullableInt(fm, 'pdf_page_offset') ?? 0;
    final links = _parseLinksList(
      YamlFrontmatterCodec.readMapList(fm, 'links'),
      defaultFromType: LinkEndpointType.source,
      defaultFromId: id,
      warnings: warnings,
    );

    return ParsedSourceFile(
      source: Source(
        id: id,
        title: title,
        author: author,
        createdAt: createdAt,
        pdfStorage: pdfStorage,
        pdfPath: pdfPath,
        pdfSha256: pdfSha256,
        pdfPageCount: pdfPageCount,
        pdfPageOffset: pdfPageOffset,
      ),
      outgoingLinks: links,
      warnings: warnings,
    );
  }

  static String encodeChapter({
    required Chapter chapter,
    required List<Capture> captures,
    required List<EntityLink> outgoingLinks,
    required Map<String, String> abstractionTitlesById,
    Source? source,
    Reflection? reflection,
    ReviewCard? reviewCard,
  }) {
    final linkedTitles = <String>{};
    for (final capture in captures) {
      if (capture.abstractionId != null) {
        final title = abstractionTitlesById[capture.abstractionId!];
        if (title != null && title.isNotEmpty) {
          linkedTitles.add(toWikiLink(title));
        }
      }
    }
    for (final link in outgoingLinks) {
      if (link.toType == LinkEndpointType.abstraction) {
        final title = abstractionTitlesById[link.toId];
        if (title != null && title.isNotEmpty) {
          linkedTitles.add(toWikiLink(title));
        }
      }
    }

    final frontmatter = <String, Object?>{
      'id': chapter.id,
      'source_id': chapter.sourceId,
      'source_title': chapter.sourceTitle,
      'chapter_title': chapter.title,
      'status': chapter.status.storageKey,
      if (chapter.contentMode == ChapterContentMode.pdfRange) ...{
        'content_mode': chapter.contentMode.storageKey,
        if (chapter.pageStart != null) 'page_start': chapter.pageStart,
        if (chapter.pageEnd != null) 'page_end': chapter.pageEnd,
      },
      'pre_question': chapter.preQuestion,
      if (chapter.preGuess != null && chapter.preGuess!.trim().isNotEmpty)
        'pre_guess': chapter.preGuess!.trim(),
      'confidence_before': chapter.confidenceBefore,
      if (chapter.surpriseLevel != null)
        'surprise_level': chapter.surpriseLevel!.storageKey,
      'created_at': chapter.createdAt.toUtc().toIso8601String(),
      'updated_at': chapter.updatedAt.toUtc().toIso8601String(),
      'linked_abstractions': linkedTitles.toList(growable: false),
      if (reviewCard != null) ...{
        'review_card_id': reviewCard.id,
        'next_review': _formatDateOnly(reviewCard.nextDueAt),
        'interval_days': reviewCard.intervalDays,
        'ease_factor': reviewCard.easeFactor,
        'repetitions': reviewCard.repetitions,
        if (reviewCard.lastErrorNote != null &&
            reviewCard.lastErrorNote!.trim().isNotEmpty)
          'last_error_note': reviewCard.lastErrorNote!.trim(),
      },
      if (reflection != null) ...{
        'reflection_id': reflection.id,
        'reflection_overlap_ratio': reflection.overlapRatio,
        'reflection_created_at': reflection.createdAt.toUtc().toIso8601String(),
      },
      if (outgoingLinks.isNotEmpty)
        'links': outgoingLinks.map(_linkToMap).toList(growable: false),
    };

    final linksByCaptureId = <String, List<EntityLink>>{};
    for (final link in outgoingLinks) {
      if (link.fromType == LinkEndpointType.capture &&
          link.toType == LinkEndpointType.abstraction) {
        linksByCaptureId.putIfAbsent(link.fromId, () => []).add(link);
      }
    }

    final body = StringBuffer()..writeln('## Зацепки');
    if (captures.isEmpty) {
      body.writeln('_Пока нет зацепок._');
    } else {
      for (final capture in captures) {
        final captureLinks = linksByCaptureId[capture.id] ?? const <EntityLink>[];
        final absId = capture.abstractionId ??
            (captureLinks.isNotEmpty ? captureLinks.first.toId : null);
        final displayAbsIds = <String>{
          if (capture.abstractionId != null) capture.abstractionId!,
          for (final link in captureLinks) link.toId,
        };
        final refTitles = <String>[
          for (final linkedId in displayAbsIds)
            if ((abstractionTitlesById[linkedId] ?? '').isNotEmpty)
              toWikiLink(abstractionTitlesById[linkedId]!),
        ];
        final relLabels = captureLinks
            .map((link) => link.relation.storageKey)
            .toList(growable: false);
        final parts = <String>[
          'id=${YamlFrontmatterCodec.encodeScalar(capture.id)}',
          'cue=${YamlFrontmatterCodec.encodeScalar(capture.marginCue)}',
          'status=${capture.status.storageKey}',
          if (absId != null) 'ref_id=${YamlFrontmatterCodec.encodeScalar(absId)}',
          if (refTitles.isNotEmpty)
            'ref=${YamlFrontmatterCodec.encodeScalar(refTitles.join(', '))}',
          if (relLabels.isNotEmpty)
            'rel=${YamlFrontmatterCodec.encodeScalar(relLabels.join(', '))}',
          if (capture.pageNumber != null) 'page=${capture.pageNumber}',
          if (capture.printedPage != null)
            'printed_page=${capture.printedPage}',
          'created_at=${YamlFrontmatterCodec.encodeScalar(capture.createdAt.toUtc().toIso8601String())}',
          if (source != null &&
              source.pdfStorage == PdfStorageMode.managed &&
              source.pdfPath != null &&
              source.pdfPath!.trim().isNotEmpty &&
              capture.pageNumber != null)
            '[[${source.pdfPath!.trim()}#page=${capture.pageNumber}|стр. ${capture.printedPage ?? capture.pageNumber}]]',
        ];
        body.writeln('- [${capture.kind.storageKey}] ${parts.join(' | ')}');
        final normalizedCaptureText =
            YamlFrontmatterCodec.normalizeLineEndings(capture.text);
        for (final line in normalizedCaptureText.split('\n')) {
          body.writeln('  > $line');
        }
      }
    }

    body
      ..writeln()
      ..writeln('## Вывод своими словами')
      ..writeln(reflectionStartMarker);
    if (reflection != null && reflection.userText.trim().isNotEmpty) {
      body.writeln(
        YamlFrontmatterCodec.normalizeLineEndings(reflection.userText.trim()),
      );
    }
    body.writeln(reflectionEndMarker);

    body
      ..writeln()
      ..writeln('## Чек-лист самопроверки')
      ..writeln(
        '- has_own_example: ${reflection?.hasOwnExample ?? false}',
      )
      ..writeln(
        '- example_note: ${YamlFrontmatterCodec.encodeScalar(reflection?.exampleNote ?? '')}',
      )
      ..writeln(
        '- preserved_constraints: ${reflection?.preservedConstraints ?? false}',
      )
      ..writeln(
        '- boundary_note: ${YamlFrontmatterCodec.encodeScalar(reflection?.boundaryNote ?? '')}',
      )
      ..writeln(
        '- explainable_without_jargon: ${reflection?.explainableWithoutJargon ?? false}',
      )
      ..writeln(
        '- open_question: ${YamlFrontmatterCodec.encodeScalar(reflection?.openQuestion ?? '')}',
      );

    body
      ..writeln()
      ..writeln('## Текст главы')
      ..writeln(bodyStartMarker);
    final chapterBody = YamlFrontmatterCodec.normalizeLineEndings(chapter.body);
    if (chapterBody.isNotEmpty) {
      body.write(chapterBody);
      body.writeln();
    }

    return YamlFrontmatterCodec.format(frontmatter, body.toString());
  }

  static ParsedChapterFile parseChapter(String rawMarkdown) {
    final doc = YamlFrontmatterCodec.parse(rawMarkdown);
    final fm = doc.frontmatter;
    final warnings = <String>[];
    final bodySectionSplit = _splitBodyMarker(doc.body);
    final structuredPart = bodySectionSplit.$1;
    final chapterText = bodySectionSplit.$2;

    final id = YamlFrontmatterCodec.readString(fm, 'id').trim();
    if (id.isEmpty) {
      throw const FormatException('Отсутствует обязательное поле id.');
    }
    final sourceId = YamlFrontmatterCodec.readString(fm, 'source_id');
    final sourceTitle = YamlFrontmatterCodec.readString(fm, 'source_title');
    final chapterTitle = YamlFrontmatterCodec.readString(fm, 'chapter_title');
    final status = ChapterStatus.fromStorageKey(
      YamlFrontmatterCodec.readNullableString(fm, 'status'),
    );
    final contentMode = ChapterContentMode.fromStorageKey(
      YamlFrontmatterCodec.readNullableString(fm, 'content_mode'),
    );
    final pageStart = YamlFrontmatterCodec.readNullableInt(fm, 'page_start');
    final pageEnd = YamlFrontmatterCodec.readNullableInt(fm, 'page_end');
    final preQuestion = YamlFrontmatterCodec.readString(fm, 'pre_question');
    final preGuess = YamlFrontmatterCodec.readNullableString(fm, 'pre_guess');
    final confidenceBefore =
        YamlFrontmatterCodec.readNullableInt(fm, 'confidence_before') ?? 3;
    final surpriseLevel = SurpriseLevel.fromStorageKey(
      YamlFrontmatterCodec.readNullableString(fm, 'surprise_level'),
    );
    final createdAt = _parseDateTime(
      YamlFrontmatterCodec.readNullableString(fm, 'created_at'),
      fieldName: 'created_at',
      warnings: warnings,
    );
    final updatedAt = _parseDateTime(
      YamlFrontmatterCodec.readNullableString(fm, 'updated_at'),
      fieldName: 'updated_at',
      warnings: warnings,
      fallback: createdAt,
    );

    final chapter = Chapter(
      id: id,
      sourceId: sourceId,
      sourceTitle: sourceTitle,
      title: chapterTitle,
      body: chapterText,
      status: status,
      preQuestion: preQuestion,
      preGuess: preGuess,
      confidenceBefore: confidenceBefore.clamp(1, 5),
      surpriseLevel: surpriseLevel,
      createdAt: createdAt,
      updatedAt: updatedAt,
      contentMode: contentMode,
      pageStart: pageStart,
      pageEnd: pageEnd,
    );

    final sections = _extractHeadings(
      structuredPart,
      allowedHeadings: _chapterSystemHeadings,
      sectionMarkers: const {
        'Вывод своими словами': (reflectionStartMarker, reflectionEndMarker),
      },
    );
    final captures = _parseCapturesSection(
      sections['Зацепки'] ?? '',
      chapterId: id,
      warnings: warnings,
    );
    final reflectionText = (sections['Вывод своими словами'] ?? '').trim();
    final checklistMap = _parseChecklistSection(
      sections['Чек-лист самопроверки'] ?? '',
    );

    final hasReflectionMetadata = fm.containsKey('reflection_id') ||
        reflectionText.isNotEmpty ||
        (checklistMap['example_note'] as String? ?? '').isNotEmpty ||
        (checklistMap['boundary_note'] as String? ?? '').isNotEmpty ||
        (checklistMap['open_question'] as String? ?? '').isNotEmpty;

    Reflection? reflection;
    if (hasReflectionMetadata) {
      reflection = Reflection(
        id: YamlFrontmatterCodec.readString(
          fm,
          'reflection_id',
          fallback: 'refl-$id',
        ),
        chapterId: id,
        userText: reflectionText,
        overlapRatio: YamlFrontmatterCodec.readNullableDouble(
              fm,
              'reflection_overlap_ratio',
            ) ??
            0.0,
        hasOwnExample: checklistMap['has_own_example'] as bool? ?? false,
        exampleNote: checklistMap['example_note'] as String? ?? '',
        preservedConstraints:
            checklistMap['preserved_constraints'] as bool? ?? false,
        boundaryNote: checklistMap['boundary_note'] as String? ?? '',
        explainableWithoutJargon:
            checklistMap['explainable_without_jargon'] as bool? ?? false,
        openQuestion: checklistMap['open_question'] as String? ?? '',
        createdAt: _parseDateTime(
          YamlFrontmatterCodec.readNullableString(fm, 'reflection_created_at'),
          fieldName: 'reflection_created_at',
          warnings: warnings,
          fallback: updatedAt,
        ),
      );
    }

    ReviewCard? reviewCard;
    final nextReviewRaw =
        YamlFrontmatterCodec.readNullableString(fm, 'next_review');
    if (nextReviewRaw != null && nextReviewRaw.trim().isNotEmpty) {
      reviewCard = ReviewCard(
        id: YamlFrontmatterCodec.readString(
          fm,
          'review_card_id',
          fallback: 'rev-ch-$id',
        ),
        targetType: ReviewTargetType.chapter,
        targetId: id,
        promptType: ReviewPromptType.chapterQuestion,
        nextDueAt: _parseDateOnly(
          nextReviewRaw,
          fieldName: 'next_review',
          warnings: warnings,
        ),
        intervalDays:
            YamlFrontmatterCodec.readNullableInt(fm, 'interval_days') ?? 1,
        easeFactor:
            YamlFrontmatterCodec.readNullableDouble(fm, 'ease_factor') ?? 2.5,
        repetitions:
            YamlFrontmatterCodec.readNullableInt(fm, 'repetitions') ?? 0,
        lastErrorNote: YamlFrontmatterCodec.readNullableString(
          fm,
          'last_error_note',
        ),
      );
    }

    final outgoingLinks = _parseLinksList(
      YamlFrontmatterCodec.readMapList(fm, 'links'),
      defaultFromType: LinkEndpointType.chapter,
      defaultFromId: id,
      warnings: warnings,
    );

    return ParsedChapterFile(
      chapter: chapter,
      captures: captures,
      outgoingLinks: outgoingLinks,
      reflection: reflection,
      reviewCard: reviewCard,
      warnings: warnings,
    );
  }

  static String encodeAbstraction({
    required Abstraction abstraction,
    required List<EntityLink> outgoingLinks,
    required Map<String, String> targetTitlesById,
    ReviewCard? reviewCard,
  }) {
    final frontmatter = <String, Object?>{
      'id': abstraction.id,
      'title': abstraction.title,
      'maturity': abstraction.maturity.storageKey,
      'created_at': abstraction.createdAt.toUtc().toIso8601String(),
      'updated_at': abstraction.updatedAt.toUtc().toIso8601String(),
      if (reviewCard != null) ...{
        'review_card_id': reviewCard.id,
        'next_review': _formatDateOnly(reviewCard.nextDueAt),
        'interval_days': reviewCard.intervalDays,
        'ease_factor': reviewCard.easeFactor,
        'repetitions': reviewCard.repetitions,
        if (reviewCard.lastErrorNote != null &&
            reviewCard.lastErrorNote!.trim().isNotEmpty)
          'last_error_note': reviewCard.lastErrorNote!.trim(),
      },
      if (outgoingLinks.isNotEmpty)
        'links': outgoingLinks.map(_linkToMap).toList(growable: false),
    };

    final body = StringBuffer()
      ..writeln('# ${abstraction.title}')
      ..writeln()
      ..writeln('## Суть своими словами')
      ..writeln(summaryStartMarker);
    final normalizedSummary = YamlFrontmatterCodec.normalizeLineEndings(
      abstraction.plainSummary.trim(),
    );
    if (normalizedSummary.isNotEmpty) {
      body.writeln(normalizedSummary);
    }
    body
      ..writeln(summaryEndMarker)
      ..writeln()
      ..writeln('## Границы применимости')
      ..writeln(boundariesStartMarker);
    final normalizedBoundaries = YamlFrontmatterCodec.normalizeLineEndings(
      abstraction.boundaries.trim(),
    );
    if (normalizedBoundaries.isNotEmpty) {
      body.writeln(normalizedBoundaries);
    }
    body
      ..writeln(boundariesEndMarker)
      ..writeln()
      ..writeln('## Связи');

    if (outgoingLinks.isEmpty) {
      body.writeln('_Связи пока не добавлены._');
    } else {
      for (final link in outgoingLinks) {
        final targetTitle = targetTitlesById[link.toId] ?? link.toId;
        final wiki = toWikiLink(targetTitle);
        final notes = <String>[
          if (link.whyNote != null && link.whyNote!.trim().isNotEmpty)
            'почему: ${link.whyNote!.trim()}',
          if (link.antiAnalogy != null && link.antiAnalogy!.trim().isNotEmpty)
            'где аналогия врёт: ${link.antiAnalogy!.trim()}',
        ];
        final suffix = notes.isEmpty ? '' : ' — ${notes.join(' | ')}';
        body.writeln('- [${link.relation.storageKey}] $wiki$suffix');
      }
    }

    return YamlFrontmatterCodec.format(frontmatter, body.toString());
  }

  static ParsedAbstractionFile parseAbstraction(String rawMarkdown) {
    final doc = YamlFrontmatterCodec.parse(rawMarkdown);
    final fm = doc.frontmatter;
    final warnings = <String>[];
    final id = YamlFrontmatterCodec.readString(fm, 'id').trim();
    if (id.isEmpty) {
      throw const FormatException('Отсутствует обязательное поле id.');
    }
    final title = YamlFrontmatterCodec.readString(fm, 'title');
    final maturity = AbstractionMaturity.fromStorageKey(
      YamlFrontmatterCodec.readNullableString(fm, 'maturity'),
    );
    final createdAt = _parseDateTime(
      YamlFrontmatterCodec.readNullableString(fm, 'created_at'),
      fieldName: 'created_at',
      warnings: warnings,
    );
    final updatedAt = _parseDateTime(
      YamlFrontmatterCodec.readNullableString(fm, 'updated_at'),
      fieldName: 'updated_at',
      warnings: warnings,
      fallback: createdAt,
    );

    final sections = _extractHeadings(
      doc.body,
      allowedHeadings: _abstractionSystemHeadings,
      sectionMarkers: const {
        'Суть своими словами': (summaryStartMarker, summaryEndMarker),
        'Границы применимости': (boundariesStartMarker, boundariesEndMarker),
      },
    );
    final plainSummary = (sections['Суть своими словами'] ?? '').trim();
    final boundaries = (sections['Границы применимости'] ?? '').trim();

    final outgoingLinks = _parseLinksList(
      YamlFrontmatterCodec.readMapList(fm, 'links'),
      defaultFromType: LinkEndpointType.abstraction,
      defaultFromId: id,
      warnings: warnings,
    );

    ReviewCard? reviewCard;
    final nextReviewRaw =
        YamlFrontmatterCodec.readNullableString(fm, 'next_review');
    if (nextReviewRaw != null && nextReviewRaw.trim().isNotEmpty) {
      reviewCard = ReviewCard(
        id: YamlFrontmatterCodec.readString(
          fm,
          'review_card_id',
          fallback: 'rev-abs-$id',
        ),
        targetType: ReviewTargetType.abstraction,
        targetId: id,
        promptType: ReviewPromptType.abstractionExplain,
        nextDueAt: _parseDateOnly(
          nextReviewRaw,
          fieldName: 'next_review',
          warnings: warnings,
        ),
        intervalDays:
            YamlFrontmatterCodec.readNullableInt(fm, 'interval_days') ?? 1,
        easeFactor:
            YamlFrontmatterCodec.readNullableDouble(fm, 'ease_factor') ?? 2.5,
        repetitions:
            YamlFrontmatterCodec.readNullableInt(fm, 'repetitions') ?? 0,
        lastErrorNote: YamlFrontmatterCodec.readNullableString(
          fm,
          'last_error_note',
        ),
      );
    }

    return ParsedAbstractionFile(
      abstraction: Abstraction(
        id: id,
        title: title,
        plainSummary: plainSummary,
        boundaries: boundaries,
        maturity: maturity,
        createdAt: createdAt,
        updatedAt: updatedAt,
      ),
      outgoingLinks: outgoingLinks,
      reviewCard: reviewCard,
      warnings: warnings,
    );
  }

  static Map<String, Object?> _linkToMap(EntityLink link) {
    return <String, Object?>{
      'id': link.id,
      'from_type': link.fromType.storageKey,
      'from_id': link.fromId,
      'to_type': link.toType.storageKey,
      'to_id': link.toId,
      'relation': link.relation.storageKey,
      if (link.whyNote != null && link.whyNote!.trim().isNotEmpty)
        'why_note': link.whyNote!.trim(),
      if (link.antiAnalogy != null && link.antiAnalogy!.trim().isNotEmpty)
        'anti_analogy': link.antiAnalogy!.trim(),
      'created_at': link.createdAt.toUtc().toIso8601String(),
    };
  }

  static List<EntityLink> _parseLinksList(
    List<Map<String, Object?>> rawList, {
    required LinkEndpointType defaultFromType,
    required String defaultFromId,
    required List<String> warnings,
  }) {
    final links = <EntityLink>[];
    for (final map in rawList) {
      final id = YamlFrontmatterCodec.readString(map, 'id').trim();
      final toId = YamlFrontmatterCodec.readString(map, 'to_id').trim();
      if (id.isEmpty || toId.isEmpty) {
        warnings.add('Пропущена связь без обязательных полей id / to_id.');
        continue;
      }
      final link = EntityLink(
        id: id,
        fromType: LinkEndpointType.fromStorageKey(
          YamlFrontmatterCodec.readNullableString(map, 'from_type') ??
              defaultFromType.storageKey,
        ),
        fromId: YamlFrontmatterCodec.readString(
          map,
          'from_id',
          fallback: defaultFromId,
        ),
        toType: LinkEndpointType.fromStorageKey(
          YamlFrontmatterCodec.readNullableString(map, 'to_type'),
        ),
        toId: toId,
        relation: LinkRelation.fromStorageKey(
          YamlFrontmatterCodec.readNullableString(map, 'relation'),
        ),
        whyNote: YamlFrontmatterCodec.readNullableString(map, 'why_note'),
        antiAnalogy: YamlFrontmatterCodec.readNullableString(map, 'anti_analogy'),
        createdAt: _parseDateTime(
          YamlFrontmatterCodec.readNullableString(map, 'created_at'),
          fieldName: 'links[$id].created_at',
          warnings: warnings,
        ),
      );
      if (!link.isValid) {
        warnings.add(
          'Связь "$id" пропущена: для типа analogy обязательно поле anti_analogy.',
        );
        continue;
      }
      links.add(link);
    }
    return links;
  }

  static (String, String) _splitBodyMarker(String body) {
    final lines = body.split('\n');
    final lineStarts = <int>[];
    var offset = 0;
    for (final line in lines) {
      lineStarts.add(offset);
      offset += line.length + 1;
    }

    final protectedStart = lines.indexOf(reflectionStartMarker);
    final protectedEnd = protectedStart != -1
        ? lines.indexOf(reflectionEndMarker, protectedStart + 1)
        : -1;
    bool isInsideProtectedReflection(int lineIdx) {
      return protectedStart != -1 &&
          protectedEnd != -1 &&
          lineIdx > protectedStart &&
          lineIdx < protectedEnd;
    }

    (String, String) extractAt(int beforeLineIdx, int markerLineIdx) {
      final before = body.substring(0, lineStarts[beforeLineIdx]);
      final textStart = lineStarts[markerLineIdx] + lines[markerLineIdx].length;
      final rawText = textStart < body.length && body[textStart] == '\n'
          ? body.substring(textStart + 1)
          : body.substring(textStart);
      final text = rawText.endsWith('\n')
          ? rawText.substring(0, rawText.length - 1)
          : rawText;
      return (before, text);
    }

    for (var i = 0; i + 1 < lines.length; i++) {
      if (isInsideProtectedReflection(i) || isInsideProtectedReflection(i + 1)) {
        continue;
      }
      if (lines[i] == '## Текст главы' && lines[i + 1] == bodyStartMarker) {
        return extractAt(i, i + 1);
      }
    }

    for (var i = 0; i < lines.length; i++) {
      if (isInsideProtectedReflection(i)) {
        continue;
      }
      if (lines[i] == bodyStartMarker) {
        return extractAt(i, i);
      }
    }

    for (var i = lines.length - 1; i >= 0; i--) {
      if (isInsideProtectedReflection(i)) {
        continue;
      }
      if (lines[i] == '## Текст главы') {
        return extractAt(i, i);
      }
    }

    return (body, '');
  }

  static Map<String, String> _extractHeadings(
    String text, {
    required Set<String> allowedHeadings,
    Map<String, (String start, String end)> sectionMarkers = const {},
  }) {
    final result = <String, String>{};
    final lines = text.split('\n');
    String? currentHeading;
    String? activeEndMarker;
    final buffer = StringBuffer();

    void flush() {
      if (currentHeading != null) {
        result[currentHeading] = buffer.toString().replaceAll(
              RegExp(r'^\n+|\n+$'),
              '',
            );
      }
      buffer.clear();
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (activeEndMarker != null) {
        if (line == activeEndMarker) {
          activeEndMarker = null;
        } else {
          buffer.writeln(line);
        }
        continue;
      }

      if (currentHeading != null) {
        final markers = sectionMarkers[currentHeading];
        if (markers != null && line == markers.$1) {
          final hasClosingMarker = lines.skip(i + 1).contains(markers.$2);
          if (hasClosingMarker) {
            activeEndMarker = markers.$2;
            buffer.clear();
            continue;
          }
          // Orphaned start marker after manual edit: ignore marker line and
          // fall back cleanly to whitelisted headings.
          continue;
        }
      }

      if (line.startsWith('## ')) {
        final candidate = line.substring(3).trim();
        if (allowedHeadings.contains(candidate)) {
          flush();
          currentHeading = candidate;
        } else if (currentHeading != null) {
          buffer.writeln(line);
        }
      } else if (currentHeading != null) {
        buffer.writeln(line);
      }
    }
    flush();
    return result;
  }

  static List<Capture> _parseCapturesSection(
    String section, {
    required String chapterId,
    required List<String> warnings,
  }) {
    if (section.isEmpty) {
      return const [];
    }
    final captures = <Capture>[];
    final lines = section.split('\n');
    final headerRegex = RegExp(r'^- \[(quote|definition)\]\s+(.+)$');

    CaptureKind? currentKind;
    Map<String, String>? currentFields;
    final quoteLines = <String>[];

    void flushCurrent() {
      if (currentKind == null || currentFields == null) {
        return;
      }
      final id = currentFields!['id'] ?? '';
      if (id.isNotEmpty) {
        captures.add(
          Capture(
            id: id,
            chapterId: chapterId,
            kind: currentKind!,
            text: quoteLines.join('\n'),
            marginCue: currentFields!['cue'] ?? '',
            status: CaptureStatus.fromStorageKey(currentFields!['status']),
            abstractionId: (currentFields!['ref_id'] ?? '').isEmpty
                ? null
                : currentFields!['ref_id'],
            createdAt: _parseDateTime(
              currentFields!['created_at'],
              fieldName: 'captures[$id].created_at',
              warnings: warnings,
            ),
            pageNumber: int.tryParse(currentFields!['page'] ?? ''),
            printedPage: int.tryParse(currentFields!['printed_page'] ?? ''),
          ),
        );
      }
      currentKind = null;
      currentFields = null;
      quoteLines.clear();
    }

    for (final line in lines) {
      final headerMatch = headerRegex.firstMatch(line);
      if (headerMatch != null) {
        flushCurrent();
        currentKind = CaptureKind.fromStorageKey(headerMatch.group(1));
        currentFields = _parseKeyValueSegments(headerMatch.group(2)!);
      } else if (currentKind != null) {
        if (line.startsWith('  > ')) {
          quoteLines.add(line.substring(4));
        } else if (line.startsWith('  >')) {
          quoteLines.add(line.substring(3));
        } else if (line.startsWith('> ')) {
          quoteLines.add(line.substring(2));
        }
      }
    }
    flushCurrent();
    return captures;
  }

  static Map<String, String> _parseKeyValueSegments(String raw) {
    final fields = <String, String>{};
    // Strip only an unquoted trailing Obsidian attachment wiki-link (`| [[...]]`)
    // so `#page=N` inside it is not parsed while `ref="[[...]]"`/`cue="[[...]]"` stay intact.
    final withoutTrailingAttachment = raw.trimRight().replaceFirst(
          RegExp(r'\s*\|\s*\[\[[^\]]+\]\]$'),
          '',
        );
    final pairRegex = RegExp(
      r'([a-zA-Z_]+)=("(?:\\.|[^"\\])*"|[^|\s]+)',
    );
    for (final match in pairRegex.allMatches(withoutTrailingAttachment)) {
      final key = match.group(1)!;
      final value = YamlFrontmatterCodec.decodeScalar(match.group(2)!);
      fields[key] = value;
    }
    return fields;
  }

  static Map<String, Object?> _parseChecklistSection(String section) {
    final map = <String, Object?>{};
    if (section.isEmpty) {
      return map;
    }
    for (final rawLine in section.split('\n')) {
      final line = rawLine.trim();
      if (!line.startsWith('- ')) {
        continue;
      }
      final colonIdx = line.indexOf(':', 2);
      if (colonIdx == -1) {
        continue;
      }
      final key = line.substring(2, colonIdx).trim();
      final valueRaw = line.substring(colonIdx + 1).trim();
      if (valueRaw == 'true') {
        map[key] = true;
      } else if (valueRaw == 'false') {
        map[key] = false;
      } else {
        map[key] = YamlFrontmatterCodec.decodeScalar(valueRaw);
      }
    }
    return map;
  }

  static String _formatDateOnly(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static DateTime _parseDateOnly(
    String? raw, {
    required String fieldName,
    required List<String> warnings,
    DateTime? fallback,
  }) {
    final defaultDate = fallback ?? DateTime.utc(2026, 1, 1);
    if (raw == null || raw.trim().isEmpty) {
      return DateTime.utc(defaultDate.year, defaultDate.month, defaultDate.day);
    }
    final trimmed = raw.trim();
    final dateOnlyMatch = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(
      trimmed,
    );
    if (dateOnlyMatch != null) {
      final y = int.parse(dateOnlyMatch.group(1)!);
      final m = int.parse(dateOnlyMatch.group(2)!);
      final d = int.parse(dateOnlyMatch.group(3)!);
      final candidate = DateTime.utc(y, m, d);
      if (candidate.year == y && candidate.month == m && candidate.day == d) {
        return candidate;
      }
      warnings.add(
        'Поле "$fieldName": некорректная дата "$trimmed", использовано резервное значение.',
      );
      return DateTime.utc(defaultDate.year, defaultDate.month, defaultDate.day);
    }
    final parsed = _tryParseStrictDateTime(trimmed);
    if (parsed == null) {
      warnings.add(
        'Поле "$fieldName": некорректная дата "$trimmed", использовано резервное значение.',
      );
      return DateTime.utc(defaultDate.year, defaultDate.month, defaultDate.day);
    }
    final utc = parsed.toUtc();
    return DateTime.utc(utc.year, utc.month, utc.day);
  }

  static DateTime _parseDateTime(
    String? raw, {
    required String fieldName,
    required List<String> warnings,
    DateTime? fallback,
  }) {
    final defaultDate = fallback ?? DateTime.utc(2026, 1, 1);
    if (raw == null || raw.trim().isEmpty) {
      return defaultDate;
    }
    final trimmed = raw.trim();
    final parsed = _tryParseStrictDateTime(trimmed);
    if (parsed == null) {
      warnings.add(
        'Поле "$fieldName": некорректная дата "$trimmed", использовано резервное значение.',
      );
      return defaultDate;
    }
    return parsed.toUtc();
  }

  static DateTime? _tryParseStrictDateTime(String trimmed) {
    final datePrefix = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(trimmed);
    if (datePrefix != null) {
      final y = int.parse(datePrefix.group(1)!);
      final m = int.parse(datePrefix.group(2)!);
      final d = int.parse(datePrefix.group(3)!);
      final check = DateTime.utc(y, m, d);
      if (check.year != y || check.month != m || check.day != d) {
        return null;
      }
    }
    return DateTime.tryParse(trimmed);
  }
}
