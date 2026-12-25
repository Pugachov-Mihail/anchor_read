import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../../domain/entities/abstraction.dart';
import '../../domain/entities/capture.dart';
import '../../domain/entities/chapter.dart';
import '../../domain/entities/entity_link.dart';
import '../../domain/entities/reflection.dart';
import '../../domain/entities/review_card.dart';
import '../../domain/entities/source.dart';
import '../../domain/entities/vault_snapshot.dart';
import '../../domain/heuristics/ru_en_normalizer.dart';
import '../../domain/repositories/index_repository.dart';
import 'sqlite_library_loader.dart';

/// Rebuildable SQLite + FTS5 query cache derived from Markdown vault files.
class SqliteIndexRepository implements IndexRepository {
  SqliteIndexRepository({
    this.dbPath,
    this.inMemory = false,
  });

  final String? dbPath;
  final bool inMemory;

  Database? _db;

  Database get _database {
    final db = _db;
    if (db == null) {
      throw StateError('SqliteIndexRepository must be initialized first.');
    }
    return db;
  }

  @override
  Future<void> initialize() async {
    if (_db != null) {
      return;
    }
    await SqliteLibraryLoader.prepareForCurrentPlatform();
    if (inMemory || dbPath == null) {
      _db = SqliteLibraryLoader.openInMemory();
    } else {
      await Directory(p.dirname(dbPath!)).create(recursive: true);
      _db = SqliteLibraryLoader.openFile(dbPath!);
    }
    _createSchema(_database);
  }

  @override
  Future<void> close() async {
    _db?.dispose();
    _db = null;
  }

  void _createSchema(Database db) {
    db.execute('''
      CREATE TABLE IF NOT EXISTS sources (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        author TEXT,
        created_at TEXT NOT NULL,
        pdf_storage TEXT,
        pdf_path TEXT,
        pdf_sha256 TEXT,
        pdf_page_count INTEGER,
        pdf_page_offset INTEGER NOT NULL DEFAULT 0
      );

      CREATE TABLE IF NOT EXISTS chapters (
        id TEXT PRIMARY KEY,
        source_id TEXT NOT NULL,
        source_title TEXT NOT NULL,
        title TEXT NOT NULL,
        body TEXT NOT NULL,
        status TEXT NOT NULL,
        pre_question TEXT NOT NULL,
        pre_guess TEXT,
        confidence_before INTEGER NOT NULL,
        surprise_level TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        content_mode TEXT NOT NULL DEFAULT 'markdown',
        page_start INTEGER,
        page_end INTEGER
      );

      CREATE TABLE IF NOT EXISTS captures (
        id TEXT PRIMARY KEY,
        chapter_id TEXT NOT NULL,
        kind TEXT NOT NULL,
        text TEXT NOT NULL,
        margin_cue TEXT NOT NULL,
        status TEXT NOT NULL,
        abstraction_id TEXT,
        created_at TEXT NOT NULL,
        page_number INTEGER,
        printed_page INTEGER
      );

      CREATE TABLE IF NOT EXISTS abstractions (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        plain_summary TEXT NOT NULL,
        boundaries TEXT NOT NULL,
        maturity TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      );

      CREATE TABLE IF NOT EXISTS links (
        id TEXT PRIMARY KEY,
        from_type TEXT NOT NULL,
        from_id TEXT NOT NULL,
        to_type TEXT NOT NULL,
        to_id TEXT NOT NULL,
        relation TEXT NOT NULL,
        why_note TEXT,
        anti_analogy TEXT,
        created_at TEXT NOT NULL
      );

      CREATE TABLE IF NOT EXISTS reflections (
        id TEXT PRIMARY KEY,
        chapter_id TEXT NOT NULL UNIQUE,
        user_text TEXT NOT NULL,
        overlap_ratio REAL NOT NULL,
        has_own_example INTEGER NOT NULL,
        example_note TEXT NOT NULL,
        preserved_constraints INTEGER NOT NULL,
        boundary_note TEXT NOT NULL,
        explainable_without_jargon INTEGER NOT NULL,
        open_question TEXT NOT NULL,
        created_at TEXT NOT NULL
      );

      CREATE TABLE IF NOT EXISTS review_cards (
        id TEXT PRIMARY KEY,
        target_type TEXT NOT NULL,
        target_id TEXT NOT NULL,
        prompt_type TEXT NOT NULL,
        next_due_at TEXT NOT NULL,
        interval_days INTEGER NOT NULL,
        ease_factor REAL NOT NULL,
        repetitions INTEGER NOT NULL,
        last_error_note TEXT
      );

      CREATE INDEX IF NOT EXISTS idx_chapters_source ON chapters(source_id);
      CREATE INDEX IF NOT EXISTS idx_captures_chapter ON captures(chapter_id);
      CREATE INDEX IF NOT EXISTS idx_captures_status ON captures(status);
      CREATE INDEX IF NOT EXISTS idx_links_from ON links(from_type, from_id);
      CREATE INDEX IF NOT EXISTS idx_links_to ON links(to_type, to_id);
      CREATE INDEX IF NOT EXISTS idx_review_due ON review_cards(next_due_at);

      CREATE VIRTUAL TABLE IF NOT EXISTS search_index USING fts5(
        entity_type UNINDEXED,
        entity_id UNINDEXED,
        title,
        normalized_text,
        raw_text UNINDEXED,
        tokenize='unicode61'
      );
    ''');

    try {
      db.execute(
        'CREATE VIRTUAL TABLE IF NOT EXISTS temp._fts5_probe USING fts5(x)',
      );
      db.execute('DROP TABLE IF EXISTS temp._fts5_probe');
    } on SqliteException catch (error) {
      throw StateError(
        'Локальная библиотека SQLite не поддерживает FTS5 (${error.message}).',
      );
    }

    _migrateSchema(db);
  }

  void _migrateSchema(Database db) {
    _ensureColumns(db, 'sources', const {
      'pdf_storage': 'TEXT',
      'pdf_path': 'TEXT',
      'pdf_sha256': 'TEXT',
      'pdf_page_count': 'INTEGER',
      'pdf_page_offset': 'INTEGER NOT NULL DEFAULT 0',
    });
    _ensureColumns(db, 'chapters', const {
      'content_mode': "TEXT NOT NULL DEFAULT 'markdown'",
      'page_start': 'INTEGER',
      'page_end': 'INTEGER',
    });
    _ensureColumns(db, 'captures', const {
      'page_number': 'INTEGER',
      'printed_page': 'INTEGER',
    });
  }

  void _ensureColumns(
    Database db,
    String table,
    Map<String, String> columns,
  ) {
    final existing = <String>{
      for (final row in db.select('PRAGMA table_info($table)'))
        row['name'] as String,
    };
    for (final entry in columns.entries) {
      if (!existing.contains(entry.key)) {
        db.execute('ALTER TABLE $table ADD COLUMN ${entry.key} ${entry.value}');
      }
    }
  }

  @override
  Future<void> rebuildFromVault(VaultSnapshot snapshot) async {
    final db = _database;
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('DELETE FROM sources');
      db.execute('DELETE FROM chapters');
      db.execute('DELETE FROM captures');
      db.execute('DELETE FROM abstractions');
      db.execute('DELETE FROM links');
      db.execute('DELETE FROM reflections');
      db.execute('DELETE FROM review_cards');
      db.execute('DELETE FROM search_index');

      for (final source in snapshot.sources) {
        _insertSource(db, source);
      }
      for (final chapter in snapshot.chapters) {
        _insertChapter(db, chapter);
      }
      for (final capture in snapshot.captures) {
        _insertCapture(db, capture);
      }
      for (final abstraction in snapshot.abstractions) {
        _insertAbstraction(db, abstraction);
      }
      for (final link in snapshot.links) {
        _insertLink(db, link);
      }
      for (final reflection in snapshot.reflections) {
        _insertReflection(db, reflection);
      }
      for (final card in snapshot.reviewCards) {
        _insertReviewCard(db, card);
      }

      // Index normalized FTS entries once all entities are inserted.
      for (final source in snapshot.sources) {
        _upsertFtsEntry(
          db,
          entityType: 'source',
          entityId: source.id,
          rawTitle: source.title,
          rawText: '${source.title} ${source.author ?? ''}',
        );
      }

      final reflectionsByChapter = {
        for (final r in snapshot.reflections) r.chapterId: r,
      };
      final capturesByChapter = <String, List<Capture>>{};
      for (final capture in snapshot.captures) {
        capturesByChapter.putIfAbsent(capture.chapterId, () => []).add(capture);
      }
      for (final chapter in snapshot.chapters) {
        final refl = reflectionsByChapter[chapter.id];
        final chCaptures = capturesByChapter[chapter.id] ?? const [];
        final combined = [
          chapter.title,
          chapter.sourceTitle,
          chapter.preQuestion,
          chapter.preGuess ?? '',
          for (final c in chCaptures) '${c.marginCue} ${c.text}',
          refl?.userText ?? '',
          refl?.openQuestion ?? '',
        ].join(' ');
        _upsertFtsEntry(
          db,
          entityType: 'chapter',
          entityId: chapter.id,
          rawTitle: chapter.title,
          rawText: combined,
        );
      }

      for (final capture in snapshot.captures) {
        _upsertFtsEntry(
          db,
          entityType: 'capture',
          entityId: capture.id,
          rawTitle: capture.marginCue,
          rawText: '${capture.marginCue} ${capture.text}',
        );
      }

      for (final abstraction in snapshot.abstractions) {
        _upsertFtsEntry(
          db,
          entityType: 'abstraction',
          entityId: abstraction.id,
          rawTitle: abstraction.title,
          rawText:
              '${abstraction.title} ${abstraction.plainSummary} ${abstraction.boundaries}',
        );
      }

      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  @override
  Future<void> upsertSource(Source source) async {
    final db = _database;
    db.execute('BEGIN IMMEDIATE');
    try {
      _insertSource(db, source);
      _upsertFtsEntry(
        db,
        entityType: 'source',
        entityId: source.id,
        rawTitle: source.title,
        rawText: '${source.title} ${source.author ?? ''}',
      );
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  @override
  Future<void> upsertChapterBundle({
    required Chapter chapter,
    required List<Capture> captures,
    required List<EntityLink> outgoingLinks,
    Reflection? reflection,
    ReviewCard? reviewCard,
  }) async {
    final db = _database;
    db.execute('BEGIN IMMEDIATE');
    try {
      final oldCaptureRows = db.select(
        'SELECT id FROM captures WHERE chapter_id = ?',
        [chapter.id],
      );
      final oldCaptureIds = [
        for (final row in oldCaptureRows) row['id'] as String,
      ];

      for (final oldCapId in oldCaptureIds) {
        db.execute(
          "DELETE FROM links WHERE from_type = 'capture' AND from_id = ?",
          [oldCapId],
        );
        db.execute(
          "DELETE FROM search_index WHERE entity_type = 'capture' AND entity_id = ?",
          [oldCapId],
        );
      }
      db.execute(
        "DELETE FROM links WHERE from_type = 'chapter' AND from_id = ?",
        [chapter.id],
      );
      db.execute('DELETE FROM captures WHERE chapter_id = ?', [chapter.id]);

      _insertChapter(db, chapter);
      for (final capture in captures) {
        _insertCapture(db, capture);
        _upsertFtsEntry(
          db,
          entityType: 'capture',
          entityId: capture.id,
          rawTitle: capture.marginCue,
          rawText: '${capture.marginCue} ${capture.text}',
        );
      }
      for (final link in outgoingLinks) {
        _insertLink(db, link);
      }
      if (reflection != null) {
        _insertReflection(db, reflection);
      }
      if (reviewCard != null) {
        _insertReviewCard(db, reviewCard);
      }

      final combined = [
        chapter.title,
        chapter.sourceTitle,
        chapter.preQuestion,
        chapter.preGuess ?? '',
        for (final c in captures) '${c.marginCue} ${c.text}',
        reflection?.userText ?? '',
        reflection?.openQuestion ?? '',
      ].join(' ');
      _upsertFtsEntry(
        db,
        entityType: 'chapter',
        entityId: chapter.id,
        rawTitle: chapter.title,
        rawText: combined,
      );

      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  @override
  Future<void> upsertAbstractionBundle({
    required Abstraction abstraction,
    required List<EntityLink> outgoingLinks,
    ReviewCard? reviewCard,
  }) async {
    final db = _database;
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute(
        "DELETE FROM links WHERE from_type = 'abstraction' AND from_id = ?",
        [abstraction.id],
      );
      _insertAbstraction(db, abstraction);
      for (final link in outgoingLinks) {
        _insertLink(db, link);
      }
      if (reviewCard != null) {
        _insertReviewCard(db, reviewCard);
      }
      _upsertFtsEntry(
        db,
        entityType: 'abstraction',
        entityId: abstraction.id,
        rawTitle: abstraction.title,
        rawText:
            '${abstraction.title} ${abstraction.plainSummary} ${abstraction.boundaries}',
      );
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  @override
  Future<List<Source>> listSources() async {
    final rows = _database.select(
      'SELECT * FROM sources ORDER BY created_at DESC',
    );
    return rows.map(_rowToSource).toList(growable: false);
  }

  @override
  Future<List<Chapter>> listChapters({String? sourceId}) async {
    final rows = sourceId == null
        ? _database.select('SELECT * FROM chapters ORDER BY updated_at DESC')
        : _database.select(
            'SELECT * FROM chapters WHERE source_id = ? ORDER BY created_at ASC',
            [sourceId],
          );
    return rows.map(_rowToChapter).toList(growable: false);
  }

  @override
  Future<List<Capture>> listCaptures({
    String? chapterId,
    CaptureStatus? status,
  }) async {
    final clauses = <String>[];
    final args = <Object?>[];
    if (chapterId != null) {
      clauses.add('chapter_id = ?');
      args.add(chapterId);
    }
    if (status != null) {
      clauses.add('status = ?');
      args.add(status.storageKey);
    }
    final where = clauses.isEmpty ? '' : 'WHERE ${clauses.join(' AND ')}';
    final rows = _database.select(
      'SELECT * FROM captures $where ORDER BY created_at DESC',
      args,
    );
    return rows.map(_rowToCapture).toList(growable: false);
  }

  @override
  Future<List<Abstraction>> listAbstractions({
    AbstractionMaturity? maturity,
    String? query,
  }) async {
    if (query != null && query.trim().isNotEmpty) {
      final hits = await searchFts(query, entityType: 'abstraction', limit: 50);
      if (hits.isEmpty) {
        return const [];
      }
      final hitIds = hits.map((h) => h.entityId).toList(growable: false);
      final placeholders = List.filled(hitIds.length, '?').join(', ');
      final rows = _database.select(
        'SELECT * FROM abstractions WHERE id IN ($placeholders)',
        hitIds,
      );
      final byId = {for (final r in rows) r['id'] as String: _rowToAbstraction(r)};
      return hitIds
          .map((id) => byId[id])
          .whereType<Abstraction>()
          .where((a) => maturity == null || a.maturity == maturity)
          .toList(growable: false);
    }

    final rows = maturity == null
        ? _database.select('SELECT * FROM abstractions ORDER BY updated_at DESC')
        : _database.select(
            'SELECT * FROM abstractions WHERE maturity = ? ORDER BY updated_at DESC',
            [maturity.storageKey],
          );
    return rows.map(_rowToAbstraction).toList(growable: false);
  }

  @override
  Future<List<EntityLink>> listLinks({
    LinkEndpointType? fromType,
    String? fromId,
    LinkEndpointType? toType,
    String? toId,
  }) async {
    final clauses = <String>[];
    final args = <Object?>[];
    if (fromType != null) {
      clauses.add('from_type = ?');
      args.add(fromType.storageKey);
    }
    if (fromId != null) {
      clauses.add('from_id = ?');
      args.add(fromId);
    }
    if (toType != null) {
      clauses.add('to_type = ?');
      args.add(toType.storageKey);
    }
    if (toId != null) {
      clauses.add('to_id = ?');
      args.add(toId);
    }
    final where = clauses.isEmpty ? '' : 'WHERE ${clauses.join(' AND ')}';
    final rows = _database.select(
      'SELECT * FROM links $where ORDER BY created_at DESC',
      args,
    );
    return rows.map(_rowToLink).toList(growable: false);
  }

  @override
  Future<Reflection?> getReflectionForChapter(String chapterId) async {
    final rows = _database.select(
      'SELECT * FROM reflections WHERE chapter_id = ? LIMIT 1',
      [chapterId],
    );
    if (rows.isEmpty) {
      return null;
    }
    return _rowToReflection(rows.first);
  }

  @override
  Future<List<Reflection>> listReflections() async {
    final rows = _database.select(
      'SELECT * FROM reflections ORDER BY created_at DESC',
    );
    return rows.map(_rowToReflection).toList(growable: false);
  }

  @override
  Future<List<ReviewCard>> listReviewCards({DateTime? dueOnOrBefore}) async {
    final rows = _database.select(
      'SELECT * FROM review_cards ORDER BY next_due_at ASC',
    );
    final cards = rows.map(_rowToReviewCard).toList(growable: false);
    if (dueOnOrBefore == null) {
      return cards;
    }
    return cards.where((c) => c.isDueOn(dueOnOrBefore)).toList(growable: false);
  }

  @override
  Future<ReviewCard?> getReviewCardForTarget(
    ReviewTargetType targetType,
    String targetId,
  ) async {
    final rows = _database.select(
      'SELECT * FROM review_cards WHERE target_type = ? AND target_id = ? LIMIT 1',
      [targetType.storageKey, targetId],
    );
    if (rows.isEmpty) {
      return null;
    }
    return _rowToReviewCard(rows.first);
  }

  @override
  Future<List<SearchHit>> searchFts(
    String query, {
    String? entityType,
    int limit = 20,
  }) async {
    final ftsMatch = _buildSanitizedFtsMatch(query);
    if (ftsMatch == null) {
      return const [];
    }

    final sql = entityType == null
        ? '''
          SELECT entity_type, entity_id, raw_text, bm25(search_index, 3.0, 1.0) AS rank
          FROM search_index
          WHERE search_index MATCH ?
          ORDER BY rank ASC
          LIMIT ?
        '''
        : '''
          SELECT entity_type, entity_id, raw_text, bm25(search_index, 3.0, 1.0) AS rank
          FROM search_index
          WHERE search_index MATCH ? AND entity_type = ?
          ORDER BY rank ASC
          LIMIT ?
        ''';

    final effectiveLimit = limit.clamp(1, 200);
    final args = entityType == null
        ? <Object?>[ftsMatch, effectiveLimit]
        : <Object?>[ftsMatch, entityType, effectiveLimit];

    final ResultSet rows;
    try {
      rows = _database.select(sql, args);
    } on SqliteException {
      return const [];
    }
    return rows
        .map(
          (row) => SearchHit(
            entityType: row['entity_type'] as String,
            entityId: row['entity_id'] as String,
            title: row['raw_text'] as String,
            snippet: row['raw_text'] as String,
            rank: (row['rank'] as num).toDouble(),
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<Set<String>> findTwoHopAbstractionIds({
    required String sourceId,
    required String chapterId,
  }) async {
    final db = _database;
    final hopOneIds = <String>{};

    // Hop 1: abstractions linked to any chapter or capture in the same source.
    final sameSourceChapters = db.select(
      'SELECT id FROM chapters WHERE source_id = ?',
      [sourceId],
    );
    final chapterIds = {
      chapterId,
      for (final r in sameSourceChapters) r['id'] as String,
    };

    if (chapterIds.isEmpty) {
      return const {};
    }

    final placeholders = List.filled(chapterIds.length, '?').join(', ');
    final chapterIdList = chapterIds.toList(growable: false);

    final directCapLinks = db.select(
      'SELECT DISTINCT abstraction_id FROM captures WHERE chapter_id IN ($placeholders) AND abstraction_id IS NOT NULL',
      chapterIdList,
    );
    for (final row in directCapLinks) {
      final absId = row['abstraction_id'] as String?;
      if (absId != null && absId.isNotEmpty) {
        hopOneIds.add(absId);
      }
    }

    final chapterLinks = db.select(
      "SELECT DISTINCT to_id FROM links WHERE from_type = 'chapter' AND from_id IN ($placeholders) AND to_type = 'abstraction'",
      chapterIdList,
    );
    for (final row in chapterLinks) {
      hopOneIds.add(row['to_id'] as String);
    }

    final captureRows = db.select(
      'SELECT id FROM captures WHERE chapter_id IN ($placeholders)',
      chapterIdList,
    );
    final captureIds = [for (final r in captureRows) r['id'] as String];
    if (captureIds.isNotEmpty) {
      final capPlaceholders = List.filled(captureIds.length, '?').join(', ');
      final capLinks = db.select(
        "SELECT DISTINCT to_id FROM links WHERE from_type = 'capture' AND from_id IN ($capPlaceholders) AND to_type = 'abstraction'",
        captureIds,
      );
      for (final row in capLinks) {
        hopOneIds.add(row['to_id'] as String);
      }
    }

    if (hopOneIds.isEmpty) {
      return const {};
    }

    // Hop 2: neighbor abstractions connected to hop-1 abstractions.
    final result = <String>{...hopOneIds};
    final hopOneList = hopOneIds.toList(growable: false);
    final absPlaceholders = List.filled(hopOneList.length, '?').join(', ');

    final outgoingAbs = db.select(
      "SELECT DISTINCT to_id FROM links WHERE from_type = 'abstraction' AND from_id IN ($absPlaceholders) AND to_type = 'abstraction'",
      hopOneList,
    );
    for (final row in outgoingAbs) {
      result.add(row['to_id'] as String);
    }

    final incomingAbs = db.select(
      "SELECT DISTINCT from_id FROM links WHERE to_type = 'abstraction' AND to_id IN ($absPlaceholders) AND from_type = 'abstraction'",
      hopOneList,
    );
    for (final row in incomingAbs) {
      result.add(row['from_id'] as String);
    }

    return result;
  }

  /// Sanitizes user queries to prevent FTS5 syntax errors from hyphens, quotes,
  /// wildcards, or boolean operators (`AND`, `OR`, `NOT`, `NEAR`).
  String? _buildSanitizedFtsMatch(String rawQuery) {
    var tokens = RuEnNormalizer.normalizeTokens(rawQuery, removeStopwords: true);
    if (tokens.isEmpty) {
      tokens = RuEnNormalizer.normalizeTokens(rawQuery, removeStopwords: false);
    }
    final sanitized = tokens
        .where(
          (token) =>
              token.isNotEmpty &&
              token != 'and' &&
              token != 'or' &&
              token != 'not' &&
              token != 'near',
        )
        .take(12)
        .toList(growable: false);

    if (sanitized.isEmpty) {
      return null;
    }

    final terms = sanitized.map((token) => '"$token"*').toList(growable: false);
    if (terms.length <= 3) {
      return terms.join(' ');
    }
    return terms.join(' OR ');
  }

  void _insertSource(Database db, Source source) {
    db.execute(
      '''
      INSERT OR REPLACE INTO sources (
        id, title, author, created_at, pdf_storage, pdf_path, pdf_sha256,
        pdf_page_count, pdf_page_offset
      )
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        source.id,
        source.title,
        source.author,
        source.createdAt.toUtc().toIso8601String(),
        source.pdfStorage?.storageKey,
        source.pdfPath,
        source.pdfSha256,
        source.pdfPageCount,
        source.pdfPageOffset,
      ],
    );
  }

  void _insertChapter(Database db, Chapter chapter) {
    db.execute(
      '''
      INSERT OR REPLACE INTO chapters (
        id, source_id, source_title, title, body, status,
        pre_question, pre_guess, confidence_before, surprise_level,
        created_at, updated_at, content_mode, page_start, page_end
      )
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        chapter.id,
        chapter.sourceId,
        chapter.sourceTitle,
        chapter.title,
        chapter.body,
        chapter.status.storageKey,
        chapter.preQuestion,
        chapter.preGuess,
        chapter.confidenceBefore,
        chapter.surpriseLevel?.storageKey,
        chapter.createdAt.toUtc().toIso8601String(),
        chapter.updatedAt.toUtc().toIso8601String(),
        chapter.contentMode.storageKey,
        chapter.pageStart,
        chapter.pageEnd,
      ],
    );
  }

  void _insertCapture(Database db, Capture capture) {
    db.execute(
      '''
      INSERT OR REPLACE INTO captures (
        id, chapter_id, kind, text, margin_cue, status, abstraction_id,
        created_at, page_number, printed_page
      )
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        capture.id,
        capture.chapterId,
        capture.kind.storageKey,
        capture.text,
        capture.marginCue,
        capture.status.storageKey,
        capture.abstractionId,
        capture.createdAt.toUtc().toIso8601String(),
        capture.pageNumber,
        capture.printedPage,
      ],
    );
  }

  void _insertAbstraction(Database db, Abstraction abstraction) {
    db.execute(
      '''
      INSERT OR REPLACE INTO abstractions (
        id, title, plain_summary, boundaries, maturity, created_at, updated_at
      )
      VALUES (?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        abstraction.id,
        abstraction.title,
        abstraction.plainSummary,
        abstraction.boundaries,
        abstraction.maturity.storageKey,
        abstraction.createdAt.toUtc().toIso8601String(),
        abstraction.updatedAt.toUtc().toIso8601String(),
      ],
    );
  }

  void _insertLink(Database db, EntityLink link) {
    db.execute(
      '''
      INSERT OR REPLACE INTO links (
        id, from_type, from_id, to_type, to_id, relation, why_note, anti_analogy, created_at
      )
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        link.id,
        link.fromType.storageKey,
        link.fromId,
        link.toType.storageKey,
        link.toId,
        link.relation.storageKey,
        link.whyNote,
        link.antiAnalogy,
        link.createdAt.toUtc().toIso8601String(),
      ],
    );
  }

  void _insertReflection(Database db, Reflection reflection) {
    db.execute(
      '''
      INSERT OR REPLACE INTO reflections (
        id, chapter_id, user_text, overlap_ratio, has_own_example, example_note,
        preserved_constraints, boundary_note, explainable_without_jargon, open_question, created_at
      )
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        reflection.id,
        reflection.chapterId,
        reflection.userText,
        reflection.overlapRatio,
        reflection.hasOwnExample ? 1 : 0,
        reflection.exampleNote,
        reflection.preservedConstraints ? 1 : 0,
        reflection.boundaryNote,
        reflection.explainableWithoutJargon ? 1 : 0,
        reflection.openQuestion,
        reflection.createdAt.toUtc().toIso8601String(),
      ],
    );
  }

  void _insertReviewCard(Database db, ReviewCard card) {
    db.execute(
      '''
      INSERT OR REPLACE INTO review_cards (
        id, target_type, target_id, prompt_type, next_due_at,
        interval_days, ease_factor, repetitions, last_error_note
      )
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        card.id,
        card.targetType.storageKey,
        card.targetId,
        card.promptType.storageKey,
        card.nextDueAt.isUtc
            ? card.nextDueAt.toIso8601String()
            : DateTime.utc(
                card.nextDueAt.year,
                card.nextDueAt.month,
                card.nextDueAt.day,
              ).toIso8601String(),
        card.intervalDays,
        card.easeFactor,
        card.repetitions,
        card.lastErrorNote,
      ],
    );
  }

  void _upsertFtsEntry(
    Database db, {
    required String entityType,
    required String entityId,
    required String rawTitle,
    required String rawText,
  }) {
    db.execute(
      'DELETE FROM search_index WHERE entity_type = ? AND entity_id = ?',
      [entityType, entityId],
    );
    db.execute(
      '''
      INSERT INTO search_index (entity_type, entity_id, title, normalized_text, raw_text)
      VALUES (?, ?, ?, ?, ?)
      ''',
      [
        entityType,
        entityId,
        RuEnNormalizer.normalizeToText(rawTitle, removeStopwords: false),
        RuEnNormalizer.normalizeToText(rawText, removeStopwords: true),
        rawTitle,
      ],
    );
  }

  Source _rowToSource(Row row) {
    return Source(
      id: row['id'] as String,
      title: row['title'] as String,
      author: row['author'] as String?,
      createdAt: DateTime.parse(row['created_at'] as String),
      pdfStorage: PdfStorageMode.fromStorageKey(row['pdf_storage'] as String?),
      pdfPath: row['pdf_path'] as String?,
      pdfSha256: row['pdf_sha256'] as String?,
      pdfPageCount: row['pdf_page_count'] as int?,
      pdfPageOffset: (row['pdf_page_offset'] as int?) ?? 0,
    );
  }

  Chapter _rowToChapter(Row row) {
    return Chapter(
      id: row['id'] as String,
      sourceId: row['source_id'] as String,
      sourceTitle: row['source_title'] as String,
      title: row['title'] as String,
      body: row['body'] as String,
      status: ChapterStatus.fromStorageKey(row['status'] as String),
      preQuestion: row['pre_question'] as String,
      preGuess: row['pre_guess'] as String?,
      confidenceBefore: row['confidence_before'] as int,
      surpriseLevel: SurpriseLevel.fromStorageKey(
        row['surprise_level'] as String?,
      ),
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
      contentMode: ChapterContentMode.fromStorageKey(
        row['content_mode'] as String?,
      ),
      pageStart: row['page_start'] as int?,
      pageEnd: row['page_end'] as int?,
    );
  }

  Capture _rowToCapture(Row row) {
    return Capture(
      id: row['id'] as String,
      chapterId: row['chapter_id'] as String,
      kind: CaptureKind.fromStorageKey(row['kind'] as String),
      text: row['text'] as String,
      marginCue: row['margin_cue'] as String,
      status: CaptureStatus.fromStorageKey(row['status'] as String),
      abstractionId: row['abstraction_id'] as String?,
      createdAt: DateTime.parse(row['created_at'] as String),
      pageNumber: row['page_number'] as int?,
      printedPage: row['printed_page'] as int?,
    );
  }

  Abstraction _rowToAbstraction(Row row) {
    return Abstraction(
      id: row['id'] as String,
      title: row['title'] as String,
      plainSummary: row['plain_summary'] as String,
      boundaries: row['boundaries'] as String,
      maturity: AbstractionMaturity.fromStorageKey(row['maturity'] as String),
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
    );
  }

  EntityLink _rowToLink(Row row) {
    return EntityLink(
      id: row['id'] as String,
      fromType: LinkEndpointType.fromStorageKey(row['from_type'] as String),
      fromId: row['from_id'] as String,
      toType: LinkEndpointType.fromStorageKey(row['to_type'] as String),
      toId: row['to_id'] as String,
      relation: LinkRelation.fromStorageKey(row['relation'] as String),
      whyNote: row['why_note'] as String?,
      antiAnalogy: row['anti_analogy'] as String?,
      createdAt: DateTime.parse(row['created_at'] as String),
    );
  }

  Reflection _rowToReflection(Row row) {
    return Reflection(
      id: row['id'] as String,
      chapterId: row['chapter_id'] as String,
      userText: row['user_text'] as String,
      overlapRatio: (row['overlap_ratio'] as num).toDouble(),
      hasOwnExample: (row['has_own_example'] as int) == 1,
      exampleNote: row['example_note'] as String,
      preservedConstraints: (row['preserved_constraints'] as int) == 1,
      boundaryNote: row['boundary_note'] as String,
      explainableWithoutJargon:
          (row['explainable_without_jargon'] as int) == 1,
      openQuestion: row['open_question'] as String,
      createdAt: DateTime.parse(row['created_at'] as String),
    );
  }

  ReviewCard _rowToReviewCard(Row row) {
    return ReviewCard(
      id: row['id'] as String,
      targetType: ReviewTargetType.fromStorageKey(row['target_type'] as String),
      targetId: row['target_id'] as String,
      promptType: ReviewPromptType.fromStorageKey(row['prompt_type'] as String),
      nextDueAt: DateTime.parse(row['next_due_at'] as String),
      intervalDays: row['interval_days'] as int,
      easeFactor: (row['ease_factor'] as num).toDouble(),
      repetitions: row['repetitions'] as int,
      lastErrorNote: row['last_error_note'] as String?,
    );
  }
}
