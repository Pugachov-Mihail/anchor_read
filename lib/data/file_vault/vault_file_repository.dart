import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../domain/entities/abstraction.dart';
import '../../domain/entities/capture.dart';
import '../../domain/entities/chapter.dart';
import '../../domain/entities/entity_link.dart';
import '../../domain/entities/reflection.dart';
import '../../domain/entities/review_card.dart';
import '../../domain/entities/source.dart';
import '../../domain/entities/vault_snapshot.dart';
import '../../domain/markdown/vault_markdown_codec.dart';
import '../../domain/markdown/yaml_frontmatter_codec.dart';
import '../../domain/repositories/vault_repository.dart';

/// Local-first Markdown + YAML vault repository with atomic writes.
class VaultFileRepository implements VaultRepository {
  VaultFileRepository(this.rootPath);

  final String rootPath;
  static const Uuid _uuid = Uuid();

  Directory get _sourcesDir => Directory(p.join(rootPath, 'sources'));
  Directory get _chaptersDir => Directory(p.join(rootPath, 'chapters'));
  Directory get _abstractionsDir => Directory(p.join(rootPath, 'abstractions'));
  Directory get _pdfAssetsDir => Directory(p.join(rootPath, 'assets', 'pdf'));

  @override
  Future<void> ensureStructure() async {
    await Directory(rootPath).create(recursive: true);
    await _sourcesDir.create(recursive: true);
    await _chaptersDir.create(recursive: true);
    await _abstractionsDir.create(recursive: true);
    await _pdfAssetsDir.create(recursive: true);
  }

  @override
  Future<VaultSnapshot> loadAll() async {
    await ensureStructure();

    final sources = <Source>[];
    final chapters = <Chapter>[];
    final captures = <Capture>[];
    final abstractions = <Abstraction>[];
    final links = <EntityLink>[];
    final reflections = <Reflection>[];
    final reviewCards = <ReviewCard>[];
    final warnings = <String>[];

    await for (final file in _listMarkdownFiles(_sourcesDir)) {
      final relPath = p.relative(file.path, from: rootPath);
      try {
        final raw = await file.readAsString();
        final parsed = VaultMarkdownCodec.parseSource(raw);
        if (parsed.source.id.isNotEmpty) {
          sources.add(parsed.source);
          links.addAll(parsed.outgoingLinks);
        }
        for (final warning in parsed.warnings) {
          warnings.add('$relPath: $warning');
        }
      } catch (error) {
        warnings.add('Файл $relPath пропущен: $error');
      }
    }

    await for (final file in _listMarkdownFiles(_chaptersDir)) {
      final relPath = p.relative(file.path, from: rootPath);
      try {
        final raw = await file.readAsString();
        final parsed = VaultMarkdownCodec.parseChapter(raw);
        if (parsed.chapter.id.isNotEmpty) {
          chapters.add(parsed.chapter);
          captures.addAll(parsed.captures);
          links.addAll(parsed.outgoingLinks);
          if (parsed.reflection != null) {
            reflections.add(parsed.reflection!);
          }
          if (parsed.reviewCard != null) {
            reviewCards.add(parsed.reviewCard!);
          }
        }
        for (final warning in parsed.warnings) {
          warnings.add('$relPath: $warning');
        }
      } catch (error) {
        warnings.add('Файл $relPath пропущен: $error');
      }
    }

    await for (final file in _listMarkdownFiles(_abstractionsDir)) {
      final relPath = p.relative(file.path, from: rootPath);
      try {
        final raw = await file.readAsString();
        final parsed = VaultMarkdownCodec.parseAbstraction(raw);
        if (parsed.abstraction.id.isNotEmpty) {
          abstractions.add(parsed.abstraction);
          links.addAll(parsed.outgoingLinks);
          if (parsed.reviewCard != null) {
            reviewCards.add(parsed.reviewCard!);
          }
        }
        for (final warning in parsed.warnings) {
          warnings.add('$relPath: $warning');
        }
      } catch (error) {
        warnings.add('Файл $relPath пропущен: $error');
      }
    }

    return VaultSnapshot(
      sources: sources,
      chapters: chapters,
      captures: captures,
      abstractions: abstractions,
      links: links,
      reflections: reflections,
      reviewCards: reviewCards,
      warnings: warnings,
    );
  }

  @override
  Future<void> saveSource(
    Source source, {
    List<EntityLink> outgoingLinks = const [],
  }) async {
    await ensureStructure();
    final relPath = VaultMarkdownCodec.sourceRelativePath(source);
    final targetPath = p.join(rootPath, relPath);
    final content = VaultMarkdownCodec.encodeSource(
      source: source,
      outgoingLinks: outgoingLinks,
    );
    await _atomicWriteString(targetPath, content);
    await _cleanupRenamedFiles(
      directory: _sourcesDir,
      entityId: source.id,
      keepPath: targetPath,
    );
  }

  @override
  Future<void> deleteSource(String sourceId) async {
    await ensureStructure();
    await _deleteById(_sourcesDir, sourceId);
  }

  @override
  Future<void> saveChapter({
    required Chapter chapter,
    required List<Capture> captures,
    required List<EntityLink> outgoingLinks,
    required List<Abstraction> allAbstractions,
    Source? source,
    Reflection? reflection,
    ReviewCard? reviewCard,
  }) async {
    await ensureStructure();
    final titlesById = {
      for (final item in allAbstractions) item.id: item.title,
    };
    final relPath = VaultMarkdownCodec.chapterRelativePath(
      chapter: chapter,
      sourceTitle: chapter.sourceTitle,
    );
    final targetPath = p.join(rootPath, relPath);
    final content = VaultMarkdownCodec.encodeChapter(
      chapter: chapter,
      captures: captures,
      outgoingLinks: outgoingLinks,
      abstractionTitlesById: titlesById,
      source: source,
      reflection: reflection,
      reviewCard: reviewCard,
    );
    await _atomicWriteString(targetPath, content);
    await _cleanupRenamedFiles(
      directory: _chaptersDir,
      entityId: chapter.id,
      keepPath: targetPath,
    );
  }

  @override
  Future<void> deleteChapter(String chapterId) async {
    await ensureStructure();
    await _deleteById(_chaptersDir, chapterId);
  }

  @override
  Future<void> saveAbstraction({
    required Abstraction abstraction,
    required List<EntityLink> outgoingLinks,
    required List<Abstraction> allAbstractions,
    ReviewCard? reviewCard,
  }) async {
    await ensureStructure();
    final titlesById = {
      for (final item in allAbstractions) item.id: item.title,
      abstraction.id: abstraction.title,
    };
    final relPath = VaultMarkdownCodec.abstractionRelativePath(abstraction);
    final targetPath = p.join(rootPath, relPath);
    final content = VaultMarkdownCodec.encodeAbstraction(
      abstraction: abstraction,
      outgoingLinks: outgoingLinks,
      targetTitlesById: titlesById,
      reviewCard: reviewCard,
    );
    await _atomicWriteString(targetPath, content);
    await _cleanupRenamedFiles(
      directory: _abstractionsDir,
      entityId: abstraction.id,
      keepPath: targetPath,
    );
  }

  @override
  Future<void> deleteAbstraction(String abstractionId) async {
    await ensureStructure();
    await _deleteById(_abstractionsDir, abstractionId);
  }

  @override
  Future<void> deleteEntitiesWithIdPrefix(String prefix) async {
    await ensureStructure();
    for (final dir in [_sourcesDir, _chaptersDir, _abstractionsDir]) {
      await for (final file in _listMarkdownFiles(dir)) {
        final id = await _readFrontmatterId(file);
        if (id != null && id.startsWith(prefix)) {
          await file.delete();
        }
      }
    }
  }

  Stream<File> _listMarkdownFiles(Directory dir) async* {
    if (!await dir.exists()) {
      return;
    }
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File && entity.path.toLowerCase().endsWith('.md')) {
        yield entity;
      }
    }
  }

  Future<String?> _readFrontmatterId(File file) async {
    try {
      final raw = await file.readAsString();
      final doc = YamlFrontmatterCodec.parse(raw);
      return YamlFrontmatterCodec.readNullableString(doc.frontmatter, 'id');
    } catch (_) {
      return null;
    }
  }

  Future<void> _cleanupRenamedFiles({
    required Directory directory,
    required String entityId,
    required String keepPath,
  }) async {
    await for (final file in _listMarkdownFiles(directory)) {
      if (p.equals(file.path, keepPath)) {
        continue;
      }
      final id = await _readFrontmatterId(file);
      if (id == entityId) {
        await file.delete();
      }
    }
  }

  Future<void> _deleteById(Directory directory, String entityId) async {
    await for (final file in _listMarkdownFiles(directory)) {
      final id = await _readFrontmatterId(file);
      if (id == entityId) {
        await file.delete();
      }
    }
  }

  /// Atomically writes [content] to a sibling `.tmp` file in the same directory,
  /// flushes it to disk, and renames it with a brief Windows retry on transient locks.
  Future<void> _atomicWriteString(String targetPath, String content) async {
    final dirPath = p.dirname(targetPath);
    await Directory(dirPath).create(recursive: true);
    final tempPath = p.join(
      dirPath,
      '.${p.basename(targetPath)}.tmp.${_uuid.v4()}',
    );
    final tempFile = File(tempPath);
    var renamed = false;
    try {
      final raf = await tempFile.open(mode: FileMode.writeOnly);
      try {
        await raf.writeString(content);
        await raf.flush();
      } finally {
        await raf.close();
      }

      const maxAttempts = 5;
      for (var attempt = 0; attempt < maxAttempts; attempt++) {
        try {
          await tempFile.rename(targetPath);
          renamed = true;
          return;
        } on FileSystemException {
          if (attempt == maxAttempts - 1) {
            rethrow;
          }
          await Future<void>.delayed(Duration(milliseconds: 20 * (attempt + 1)));
        }
      }
    } finally {
      if (!renamed && await tempFile.exists()) {
        try {
          await tempFile.delete();
        } on FileSystemException {
          // Best-effort cleanup if host holds a transient lock.
        }
      }
    }
  }
}
