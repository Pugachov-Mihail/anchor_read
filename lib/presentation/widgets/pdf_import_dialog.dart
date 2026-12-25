import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../domain/entities/source.dart';
import '../../domain/pdf/pdf_page_diagnostics.dart';
import '../../domain/repositories/pdf_document_service.dart';
import '../state/providers.dart';
import '../theme/domain_labels.dart';

/// Multi-step modal dialog to import a PDF file as a [Source] (`managed` or
/// `external`) and create chapters from TOC bookmarks, a single article, or a manual range.
class PdfImportDialog extends ConsumerStatefulWidget {
  const PdfImportDialog({
    super.key,
    this.initialFilePath,
  });

  final String? initialFilePath;

  @override
  ConsumerState<PdfImportDialog> createState() => _PdfImportDialogState();
}

enum _ChapterCreationMode {
  toc,
  manual,
}

class _PdfImportDialogState extends ConsumerState<PdfImportDialog> {
  final _titleController = TextEditingController();
  final _authorController = TextEditingController();
  final _offsetController = TextEditingController(text: '0');

  final _manualTitleController = TextEditingController();
  final _pageStartController = TextEditingController(text: '1');
  final _pageEndController = TextEditingController(text: '1');
  final _preQuestionController = TextEditingController();
  final _preGuessController = TextEditingController();

  PdfStorageMode _storageMode = PdfStorageMode.managed;
  _ChapterCreationMode _chapterMode = _ChapterCreationMode.manual;
  PdfDocumentMetadata? _metadata;
  List<PdfTocDraft> _tocDrafts = const [];
  final Set<int> _selectedTocIndices = <int>{};

  bool _deferBatchQuestions = false;
  int _confidence = 3;
  bool _inspecting = false;
  bool _saving = false;
  bool _runningPreflight = false;
  int _preflightGeneration = 0;
  PdfBookDiagnosticReport? _preflightReport;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _offsetController.addListener(() => setState(() {}));
    _pageStartController.addListener(() => setState(() {}));
    _pageEndController.addListener(() => setState(() {}));
    if (widget.initialFilePath != null &&
        widget.initialFilePath!.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _inspectPath(widget.initialFilePath!);
      });
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _authorController.dispose();
    _offsetController.dispose();
    _manualTitleController.dispose();
    _pageStartController.dispose();
    _pageEndController.dispose();
    _preQuestionController.dispose();
    _preGuessController.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final picked =
        await ref.read(vaultControllerProvider.notifier).pickPdfFilePath();
    if (picked == null || picked.trim().isEmpty) {
      return;
    }
    await _inspectPath(picked);
  }

  Future<void> _inspectPath(String filePath) async {
    _preflightGeneration++;
    setState(() {
      _inspecting = true;
      _runningPreflight = false;
      _preflightReport = null;
      _errorText = null;
    });
    try {
      final meta = await ref
          .read(vaultControllerProvider.notifier)
          .inspectPdfFile(filePath);
      if (!mounted) return;
      final drafts = buildTocChapterDrafts(meta.outline, meta.pageCount);
      final baseName = p.basenameWithoutExtension(filePath);
      setState(() {
        _metadata = meta;
        _tocDrafts = drafts;
        _selectedTocIndices
          ..clear()
          ..addAll(drafts.isNotEmpty ? [0] : const []);
        _chapterMode = drafts.isNotEmpty
            ? _ChapterCreationMode.toc
            : _ChapterCreationMode.manual;
        if (_titleController.text.trim().isEmpty) {
          _titleController.text = baseName;
        }
        if (_manualTitleController.text.trim().isEmpty) {
          _manualTitleController.text =
              meta.pageCount <= 20 ? baseName : 'Глава 1';
        }
        _pageStartController.text = '1';
        _pageEndController.text = '${meta.pageCount.clamp(1, 20)}';
        _inspecting = false;
      });
      unawaited(_runPreflight(meta.filePath, meta.pageCount));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _inspecting = false;
        _errorText = 'Не удалось прочитать PDF: $error';
      });
    }
  }

  Future<void> _runPreflight(String filePath, int pageCount) async {
    if (pageCount < 1) return;
    final gen = ++_preflightGeneration;
    if (!mounted) return;
    setState(() => _runningPreflight = true);
    try {
      final samplePages = PdfPageDiagnostics.pickSamplePages(
        totalPages: pageCount,
        sampleLimit: 5,
      );
      final extracted = await ref
          .read(vaultControllerProvider.notifier)
          .extractSampledPdfPages(filePath, samplePages);
      if (!mounted || gen != _preflightGeneration) return;
      final report = const PdfPageDiagnostics().buildBookDiagnosticReport(
        title: _titleController.text.trim().isEmpty
            ? p.basenameWithoutExtension(filePath)
            : _titleController.text.trim(),
        totalPages: pageCount,
        extractedPages: extracted,
      );
      setState(() {
        _preflightReport = report;
        _runningPreflight = false;
      });
    } catch (_) {
      if (!mounted || gen != _preflightGeneration) return;
      setState(() => _runningPreflight = false);
    }
  }

  Widget _buildPreflightSummary(BuildContext context) {
    final theme = Theme.of(context);
    if (_runningPreflight) {
      return const Padding(
        key: Key('pdf_import_preflight_summary'),
        padding: EdgeInsets.only(top: 8),
        child: Row(
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 8),
            Expanded(
              child: Text('Проверяю текстовый слой по выборке страниц...'),
            ),
          ],
        ),
      );
    }
    final report = _preflightReport;
    if (report == null || report.sampledPages.isEmpty) {
      return const SizedBox.shrink();
    }

    final good = report.countByStatus(PdfLayerStatus.good);
    final noisy = report.countByStatus(PdfLayerStatus.noisy);
    final garbled = report.countByStatus(PdfLayerStatus.garbled);
    final scan = report.countByStatus(PdfLayerStatus.likelyScan);
    final unresolved = <String>{
      for (final r in report.sampledPages) ...r.unresolvedFonts,
    }.toList()
      ..sort();

    final PdfLayerStatus overall;
    final String advice;
    if (garbled > 0) {
      overall = PdfLayerStatus.garbled;
      advice = 'В читалке доступен режим «Текст» и ручная очистка.';
    } else if (scan == report.sampledPages.length) {
      overall = PdfLayerStatus.likelyScan;
      advice = 'Текстовый слой отсутствует — цитаты можно вводить вручную.';
    } else if (noisy > 0 || scan > 0) {
      overall = PdfLayerStatus.noisy;
      advice = 'Встречаются переносы или сканы — очистка включена по умолчанию.';
    } else {
      overall = PdfLayerStatus.good;
      advice = 'Текстовый слой читается чисто.';
    }

    return Container(
      key: const Key('pdf_import_preflight_summary'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Chip(
                label: Text(DomainLabels.pdfLayerStatus(overall)),
                visualDensity: VisualDensity.compact,
              ),
              Text(
                'Выборка ${report.sampledPages.length} стр.: хороших $good, шумных $noisy, битых $garbled, сканов $scan',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(advice, style: theme.textTheme.bodySmall),
          if (unresolved.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Без системной замены шрифтов: ${unresolved.join(', ')}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.secondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  int get _parsedOffset => int.tryParse(_offsetController.text.trim()) ?? 0;

  bool get _hasRangeOver50 {
    if (_metadata == null) return false;
    if (_chapterMode == _ChapterCreationMode.toc) {
      for (final idx in _selectedTocIndices) {
        final draft = _tocDrafts[idx];
        if (draft.pageEnd - draft.pageStart + 1 > 50) {
          return true;
        }
      }
      return false;
    }
    final start = int.tryParse(_pageStartController.text.trim()) ?? 1;
    final end = int.tryParse(_pageEndController.text.trim()) ?? start;
    return end - start + 1 > 50;
  }

  String _formatFileSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} МБ';
    }
    return '${(bytes / 1024).ceil()} КБ';
  }

  Future<void> _submit() async {
    final meta = _metadata;
    if (meta == null) {
      setState(() => _errorText = 'Сначала выберите PDF-файл.');
      return;
    }
    final sourceTitle = _titleController.text.trim();
    if (sourceTitle.isEmpty) {
      setState(() => _errorText = 'Введите название источника.');
      return;
    }

    final chapters = <
        ({
          String title,
          int pageStart,
          int pageEnd,
          String preQuestion,
          String? preGuess,
          int confidenceBefore,
        })>[];

    final sharedQuestion = _preQuestionController.text.trim();
    final guess = _preGuessController.text.trim();

    if (_chapterMode == _ChapterCreationMode.toc && _tocDrafts.isNotEmpty) {
      if (_selectedTocIndices.isEmpty) {
        setState(() => _errorText = 'Выберите хотя бы один пункт оглавления или перейдите в ручной диапазон.');
        return;
      }
      final sorted = _selectedTocIndices.toList()..sort();
      final isBatchMulti = sorted.length > 1;
      if ((!isBatchMulti || !_deferBatchQuestions) && sharedQuestion.isEmpty) {
        setState(
          () => _errorText =
              'Задайте вопрос контракта до чтения (или отметьте отложенный вопрос для пакетного импорта 2+ глав).',
        );
        return;
      }
      for (final idx in sorted) {
        final draft = _tocDrafts[idx];
        chapters.add((
          title: draft.title,
          pageStart: draft.pageStart,
          pageEnd: draft.pageEnd,
          preQuestion:
              isBatchMulti && _deferBatchQuestions ? '' : sharedQuestion,
          preGuess: guess.isEmpty ? null : guess,
          confidenceBefore: _confidence,
        ));
      }
    } else {
      final chTitle = _manualTitleController.text.trim();
      final start = int.tryParse(_pageStartController.text.trim());
      final end = int.tryParse(_pageEndController.text.trim());
      if (chTitle.isEmpty) {
        setState(() => _errorText = 'Введите название главы.');
        return;
      }
      if (start == null ||
          end == null ||
          start < 1 ||
          end < start ||
          end > meta.pageCount) {
        setState(
          () => _errorText =
              'Укажите корректный диапазон страниц от 1 до ${meta.pageCount}.',
        );
        return;
      }
      if (sharedQuestion.isEmpty) {
        setState(
          () => _errorText = 'Задайте вопрос контракта главы до начала чтения.',
        );
        return;
      }
      chapters.add((
        title: chTitle,
        pageStart: start,
        pageEnd: end,
        preQuestion: sharedQuestion,
        preGuess: guess.isEmpty ? null : guess,
        confidenceBefore: _confidence,
      ));
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });

    try {
      await ref.read(vaultControllerProvider.notifier).importPdfSource(
            title: sourceTitle,
            author: _authorController.text,
            pickedFilePath: meta.filePath,
            storageMode: _storageMode,
            pdfPageOffset: _parsedOffset,
            metadata: meta,
            chapters: chapters,
            allowDeferredQuestions:
                chapters.length > 1 && _deferBatchQuestions,
          );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorText = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meta = _metadata;
    final offset = _parsedOffset;
    final previewPdfPage = meta == null
        ? (offset >= 0 ? offset + 1 : 1)
        : (offset >= 0 ? offset + 1 : 1).clamp(1, meta.pageCount);
    final previewPrinted = previewPdfPage - offset;

    final isBatchSelected = _chapterMode == _ChapterCreationMode.toc &&
        _selectedTocIndices.length > 1;

    return AlertDialog(
      title: const Text('Импорт PDF-источника'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.icon(
                    key: const Key('pdf_pick_file_btn'),
                    onPressed: _inspecting || _saving ? null : _pickFile,
                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                    label: Text(meta == null ? 'Выбрать PDF-файл' : 'Сменить PDF'),
                  ),
                  if (_inspecting) const CircularProgressIndicator(),
                  if (meta != null && !_inspecting)
                    Text(
                      '${p.basename(meta.filePath)} • ${_formatFileSize(meta.fileSizeBytes)} • ${meta.pageCount} стр.',
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
              if (meta != null) ...[
                _buildPreflightSummary(context),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('pdf_source_title_field'),
                  controller: _titleController,
                  decoration: const InputDecoration(
                    labelText: 'Название книги или статьи *',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('pdf_source_author_field'),
                  controller: _authorController,
                  decoration: const InputDecoration(
                    labelText: 'Автор (опционально)',
                  ),
                ),
                const SizedBox(height: 12),
                Text('Хранение PDF:', style: theme.textTheme.titleSmall),
                const SizedBox(height: 6),
                SegmentedButton<PdfStorageMode>(
                  segments: const [
                    ButtonSegment(
                      value: PdfStorageMode.managed,
                      label: Text('Скопировать в хранилище'),
                    ),
                    ButtonSegment(
                      value: PdfStorageMode.external,
                      label: Text('Ссылка на внешний файл'),
                    ),
                  ],
                  selected: {_storageMode},
                  onSelectionChanged: (set) =>
                      setState(() => _storageMode = set.first),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 190,
                      child: TextField(
                        key: const Key('pdf_page_offset_field'),
                        controller: _offsetController,
                        keyboardType: const TextInputType.numberWithOptions(
                          signed: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Смещение страниц (offset)',
                          hintText: '0',
                        ),
                      ),
                    ),
                    Chip(
                      label: Text(
                        'PDF стр. $previewPdfPage → печатная стр. ${previewPrinted > 0 ? previewPrinted : '—'}',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Divider(),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Создание глав:', style: theme.textTheme.titleSmall),
                    if (_tocDrafts.isNotEmpty)
                      ChoiceChip(
                        label: Text('Из оглавления (${_tocDrafts.length})'),
                        selected: _chapterMode == _ChapterCreationMode.toc,
                        onSelected: (_) => setState(
                          () => _chapterMode = _ChapterCreationMode.toc,
                        ),
                      ),
                    ChoiceChip(
                      label: const Text('Ручной диапазон'),
                      selected: _chapterMode == _ChapterCreationMode.manual,
                      onSelected: (_) => setState(
                        () => _chapterMode = _ChapterCreationMode.manual,
                      ),
                    ),
                    if (meta.pageCount <= 20)
                      OutlinedButton.icon(
                        key: const Key('pdf_whole_article_btn'),
                        onPressed: () {
                          setState(() {
                            _chapterMode = _ChapterCreationMode.manual;
                            if (_manualTitleController.text.trim().isEmpty) {
                              _manualTitleController.text =
                                  _titleController.text.trim();
                            }
                            _pageStartController.text = '1';
                            _pageEndController.text = '${meta.pageCount}';
                          });
                        },
                        icon: const Icon(Icons.article_outlined, size: 16),
                        label: Text(
                          'Вся статья как одна глава (1–${meta.pageCount})',
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                if (_chapterMode == _ChapterCreationMode.toc &&
                    _tocDrafts.isNotEmpty) ...[
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: () {
                          setState(() {
                            _selectedTocIndices.addAll(
                              List<int>.generate(_tocDrafts.length, (i) => i),
                            );
                          });
                        },
                        child: const Text('Выбрать все'),
                      ),
                      TextButton(
                        onPressed: () =>
                            setState(() => _selectedTocIndices.clear()),
                        child: const Text('Снять выбор'),
                      ),
                    ],
                  ),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 200),
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: theme.colorScheme.outlineVariant,
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: _tocDrafts.length,
                      itemBuilder: (ctx, idx) {
                        final draft = _tocDrafts[idx];
                        final checked = _selectedTocIndices.contains(idx);
                        return CheckboxListTile(
                          dense: true,
                          value: checked,
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: EdgeInsets.only(
                            left: 8.0 + (draft.depth.clamp(0, 3) * 14.0),
                            right: 10,
                          ),
                          title: Text(draft.title),
                          subtitle: Text(
                            'стр. ${draft.pageStart}–${draft.pageEnd}',
                          ),
                          onChanged: (val) {
                            setState(() {
                              if (val == true) {
                                _selectedTocIndices.add(idx);
                              } else {
                                _selectedTocIndices.remove(idx);
                              }
                            });
                          },
                        );
                      },
                    ),
                  ),
                ] else ...[
                  TextField(
                    key: const Key('pdf_manual_chapter_title_field'),
                    controller: _manualTitleController,
                    decoration: const InputDecoration(
                      labelText: 'Название главы *',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      SizedBox(
                        width: 140,
                        child: TextField(
                          key: const Key('pdf_page_start_field'),
                          controller: _pageStartController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Стр. начала *',
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 140,
                        child: TextField(
                          key: const Key('pdf_page_end_field'),
                          controller: _pageEndController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Стр. конца *',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (_hasRangeOver50) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color:
                          theme.colorScheme.secondary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'Подсказка: диапазон превышает 50 страниц. Рекомендуется разбить чтение на меньшие главы для качественного слепого закрытия.',
                    ),
                  ),
                ],
                if (isBatchSelected) ...[
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    key: const Key('pdf_defer_questions_checkbox'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _deferBatchQuestions,
                    title: const Text('Задам вопрос при открытии каждой главы'),
                    onChanged: (v) =>
                        setState(() => _deferBatchQuestions = v ?? false),
                  ),
                ],
                if (!isBatchSelected || !_deferBatchQuestions) ...[
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('pdf_contract_question_field'),
                    controller: _preQuestionController,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: isBatchSelected
                          ? 'Общий вопрос контракта для выбранных глав *'
                          : 'Контракт: вопрос к главе до чтения *',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _preGuessController,
                    decoration: const InputDecoration(
                      labelText: 'Исходная гипотеза (опционально)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Flexible(child: Text('Уверенность (1–5): ')),
                      Expanded(
                        child: Slider(
                          value: _confidence.toDouble(),
                          min: 1,
                          max: 5,
                          divisions: 4,
                          label: '$_confidence',
                          onChanged: (v) =>
                              setState(() => _confidence = v.round()),
                        ),
                      ),
                      Text('$_confidence/5'),
                    ],
                  ),
                ],
              ],
              if (_errorText != null) ...[
                const SizedBox(height: 10),
                Text(
                  _errorText!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Отмена'),
        ),
        FilledButton(
          key: const Key('pdf_import_submit_btn'),
          onPressed: meta == null || _saving ? null : _submit,
          child: const Text('Импортировать PDF'),
        ),
      ],
    );
  }
}
