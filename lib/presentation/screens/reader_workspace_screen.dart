import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/pdf/pdf_vault_storage.dart';
import '../../domain/entities/capture.dart';
import '../../domain/entities/chapter.dart';
import '../../domain/entities/source.dart';
import '../../domain/services/anchor_read_engine.dart';
import '../state/providers.dart';
import '../state/vault_state.dart';
import '../theme/domain_labels.dart';
import '../widgets/capture_form_panel.dart';
import '../widgets/chapter_contract_dialog.dart';
import '../widgets/pdf_import_dialog.dart';
import '../widgets/pdf_reader_pane.dart';
import 'blind_closure_screen.dart';

/// Sources catalog and Split-Screen active reading workspace.
class ReaderWorkspaceScreen extends ConsumerStatefulWidget {
  const ReaderWorkspaceScreen({
    super.key,
    required this.isDesktop,
    required this.onNavigateToInbox,
    this.onOpenHelp,
    this.focusCaptureSignal,
    this.triggerCloseChapterSignal,
  });

  final bool isDesktop;
  final VoidCallback onNavigateToInbox;
  final VoidCallback? onOpenHelp;
  final ValueNotifier<int>? focusCaptureSignal;
  final ValueNotifier<int>? triggerCloseChapterSignal;

  @override
  ConsumerState<ReaderWorkspaceScreen> createState() =>
      _ReaderWorkspaceScreenState();
}

class _ReaderWorkspaceScreenState extends ConsumerState<ReaderWorkspaceScreen> {
  final _captureTextController = TextEditingController();
  final _deferredContractQuestionController = TextEditingController();
  final _deferredContractGuessController = TextEditingController();

  bool _paragraphFallbackMode = false;
  String _cachedSelection = '';
  int? _cachedPdfPageNumber;
  int? _cachedPdfPrintedPage;
  CaptureKind? _requestedCaptureKind;
  int _requestedCaptureKindSignal = 0;
  bool _dismissedGuideBanner = false;
  bool _inBlindClosure = false;
  int _deferredConfidence = 3;
  bool _savingDeferredContract = false;
  String? _deferredContractChapterId;

  @override
  void initState() {
    super.initState();
    widget.focusCaptureSignal?.addListener(_onFocusCaptureShortcut);
    widget.triggerCloseChapterSignal?.addListener(_onCloseChapterShortcut);
  }

  @override
  void dispose() {
    widget.focusCaptureSignal?.removeListener(_onFocusCaptureShortcut);
    widget.triggerCloseChapterSignal?.removeListener(_onCloseChapterShortcut);
    _captureTextController.dispose();
    _deferredContractQuestionController.dispose();
    _deferredContractGuessController.dispose();
    super.dispose();
  }

  void _onFocusCaptureShortcut() {
    if (!mounted) return;
    if (!widget.isDesktop) {
      final state = ref.read(vaultControllerProvider);
      final ch = state.selectedChapter;
      if (ch != null) {
        _openMobileCaptureSheet(ch, state);
      }
    }
  }

  void _onCloseChapterShortcut() {
    if (!mounted) return;
    final state = ref.read(vaultControllerProvider);
    final ch = state.selectedChapter;
    if (ch != null) {
      _openBlindClosure(ch, state);
    }
  }

  Future<void> _openCreateSourceDialog() async {
    final titleController = TextEditingController();
    final authorController = TextEditingController();
    String? error;

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Новый источник'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    labelText: 'Название книги, статьи или курса *',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: authorController,
                  decoration: const InputDecoration(
                    labelText: 'Автор (опционально)',
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    error!,
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  await ref
                      .read(vaultControllerProvider.notifier)
                      .createSource(
                        title: titleController.text,
                        author: authorController.text,
                      );
                  if (ctx.mounted) Navigator.of(ctx).pop(true);
                } on DomainValidationException catch (e) {
                  setDialogState(() => error = e.message);
                }
              },
              child: const Text('Создать'),
            ),
          ],
        ),
      ),
    );

    titleController.dispose();
    authorController.dispose();
    if (created == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Источник добавлен.')),
      );
    }
  }

  Future<void> _openCreateChapterDialog(Source source) async {
    await showDialog<bool>(
      context: context,
      builder: (_) => ChapterContractDialog(
        sourceId: source.id,
        sourceTitle: source.title,
        hasPdf: source.hasPdf,
        pdfPageCount: source.pdfPageCount,
      ),
    );
  }

  Future<void> _openImportPdfDialog() async {
    await showDialog<bool>(
      context: context,
      builder: (_) => const PdfImportDialog(),
    );
  }

  Future<void> _relinkPdfForSource(Source source) async {
    final notifier = ref.read(vaultControllerProvider.notifier);
    final picked = await notifier.pickPdfFilePath();
    if (picked == null || picked.trim().isEmpty) return;
    await notifier.relinkSourcePdf(
      sourceId: source.id,
      newFilePath: picked.trim(),
    );
  }

  Future<void> _extractToMarkdown(Chapter chapter) async {
    try {
      final created = await ref
          .read(vaultControllerProvider.notifier)
          .extractPdfChapterToMarkdown(chapterId: chapter.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Создана Markdown-глава «${created.title}».'),
          ),
        );
      }
    } on DomainValidationException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    }
  }

  Future<void> _saveDeferredContract(Chapter chapter) async {
    final question = _deferredContractQuestionController.text.trim();
    if (question.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Задайте вопрос контракта главы до начала чтения.'),
        ),
      );
      return;
    }
    setState(() => _savingDeferredContract = true);
    try {
      await ref.read(vaultControllerProvider.notifier).updateChapterContract(
            chapterId: chapter.id,
            preQuestion: question,
            preGuess: _deferredContractGuessController.text,
            confidenceBefore: _deferredConfidence,
          );
      if (mounted) {
        setState(() {
          _savingDeferredContract = false;
          _deferredContractQuestionController.clear();
          _deferredContractGuessController.clear();
        });
      }
    } on DomainValidationException catch (e) {
      if (mounted) {
        setState(() => _savingDeferredContract = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    }
  }

  Future<void> _importIntoChapter(Chapter chapter) async {
    final file =
        await ref.read(vaultControllerProvider.notifier).importTextFile();
    if (file == null) return;
    await ref.read(vaultControllerProvider.notifier).updateChapterText(
          chapterId: chapter.id,
          newBody: file.content,
        );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Текст загружен из ${file.name}')),
      );
    }
  }

  Future<void> _openBlindClosure(Chapter chapter, VaultUiState state) async {
    if (!chapter.hasContractQuestion) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Сначала сформулируйте вопрос контракта главы перед слепым закрытием.',
          ),
        ),
      );
      return;
    }
    final chapterCaptures = state.captures
        .where((c) => c.chapterId == chapter.id)
        .toList(growable: false);
    final absTitleMap = {for (final a in state.abstractions) a.id: a.title};
    final linkedAbsIds = <String>{
      for (final cap in chapterCaptures)
        if (cap.abstractionId != null) cap.abstractionId!,
      for (final link in state.links)
        if (link.fromId == chapter.id && link.toId.isNotEmpty) link.toId,
    };
    final existingReflection = state.reflections
        .where((r) => r.chapterId == chapter.id)
        .firstOrNull;

    setState(() => _inBlindClosure = true);
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => BlindClosureScreen(
            chapterId: chapter.id,
            chapterTitle: chapter.title,
            preQuestion: chapter.preQuestion,
            preGuess: chapter.preGuess,
            confidenceBefore: chapter.confidenceBefore,
            marginCues:
                chapterCaptures.map((c) => c.marginCue).toList(growable: false),
            linkedAbstractionTitles: linkedAbsIds
                .map((id) => absTitleMap[id])
                .whereType<String>()
                .toList(growable: false),
            initialReflectionText: existingReflection?.userText ?? '',
            initialSurpriseLevel:
                chapter.surpriseLevel ?? SurpriseLevel.confirmed,
            initialOpenQuestion: existingReflection?.openQuestion ?? '',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _inBlindClosure = false);
      }
    }
  }

  void _sendSelectionToForm(String selectedText, {bool isDefinition = false}) {
    final trimmed = selectedText.trim();
    if (trimmed.isEmpty) return;
    setState(() {
      _captureTextController.text = trimmed;
      _requestedCaptureKind =
          isDefinition ? CaptureKind.definition : CaptureKind.quote;
      _requestedCaptureKindSignal++;
    });
    if (!widget.isDesktop) {
      final state = ref.read(vaultControllerProvider);
      final chapter = state.selectedChapter;
      if (chapter != null) {
        _openMobileCaptureSheet(
          chapter,
          state,
          source: state.selectedSource,
        );
      }
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isDefinition
              ? 'Фрагмент перенесён в форму как определение — добавьте крючок.'
              : 'Фрагмент перенесён в форму как цитата — добавьте крючок.',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _openMobileCaptureSheet(
    Chapter chapter,
    VaultUiState state, {
    Source? source,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final printedPage = _cachedPdfPrintedPage ??
              (_cachedPdfPageNumber != null
                  ? source?.computePrintedPage(_cachedPdfPageNumber!)
                  : null);
          return Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 16,
              bottom: MediaQuery.viewInsetsOf(ctx).bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    chapter.hasContractQuestion
                        ? 'Контракт: ${chapter.preQuestion}'
                        : 'Сначала задайте вопрос контракта главы.',
                    style: Theme.of(ctx).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 12),
                  CaptureFormPanel(
                    chapterId: chapter.id,
                    abstractions: state.abstractions,
                    textController: _captureTextController,
                    capturedPageNumber: _cachedPdfPageNumber,
                    capturedPrintedPage: printedPage,
                    requestedKind: _requestedCaptureKind,
                    requestedKindSignal: _requestedCaptureKindSignal,
                    enabled: chapter.hasContractQuestion,
                    showPdfCleanupControls: chapter.isPdfRange,
                    onResetPage: () {
                      if (mounted) {
                        setState(() {
                          _cachedPdfPageNumber = null;
                          _cachedPdfPrintedPage = null;
                        });
                      }
                      setSheetState(() {});
                    },
                    onNavigateToInbox: () {
                      Navigator.of(ctx).pop();
                      widget.onNavigateToInbox();
                    },
                    onSaved: () {
                      if (mounted) {
                        setState(() {
                          _cachedSelection = '';
                          _cachedPdfPageNumber = null;
                          _cachedPdfPrintedPage = null;
                        });
                      }
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(vaultControllerProvider);
    final selectedSource = state.selectedSource;
    final chaptersForSource = selectedSource == null
        ? const <Chapter>[]
        : state.chapters
            .where((c) => c.sourceId == selectedSource.id)
            .toList(growable: false);
    final selectedChapter = state.selectedChapter;

    if (selectedChapter?.id != _deferredContractChapterId) {
      _deferredContractChapterId = selectedChapter?.id;
      _deferredContractQuestionController.clear();
      _deferredContractGuessController.clear();
      _deferredConfidence = 3;
      _cachedSelection = '';
      _cachedPdfPageNumber = null;
      _cachedPdfPrintedPage = null;
    }

    if (selectedChapter != null &&
        selectedChapter.isPdfRange &&
        selectedSource != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref
              .read(vaultControllerProvider.notifier)
              .ensurePdfIntegrityCheckedInBackground(selectedSource);
        }
      });
    }

    return Column(
      children: [
        _buildTopBar(
          context: context,
          state: state,
          selectedSource: selectedSource,
          chaptersForSource: chaptersForSource,
          selectedChapter: selectedChapter,
        ),
        const Divider(height: 1),
        Expanded(
          child: selectedSource == null
              ? _buildEmptyState(
                  context,
                  title: 'Нет источников',
                  subtitle:
                      'Создайте первый источник (книгу, статью или конспект), чтобы задать контракт главы.',
                  actionLabel: 'Создать источник',
                  onAction: _openCreateSourceDialog,
                  secondaryActionLabel: 'Импорт PDF',
                  onSecondaryAction: _openImportPdfDialog,
                )
              : selectedChapter == null
                  ? _buildEmptyState(
                      context,
                      title: 'В источнике «${selectedSource.title}» пока нет глав',
                      subtitle:
                          'Перед чтением сформулируйте вопрос контракта главы.',
                      actionLabel: 'Создать главу',
                      onAction: () => _openCreateChapterDialog(selectedSource),
                    )
                  : widget.isDesktop
                      ? _buildDesktopSplit(
                          context,
                          state,
                          selectedChapter,
                          selectedSource,
                        )
                      : _buildMobileReader(
                          context,
                          state,
                          selectedChapter,
                          selectedSource,
                        ),
        ),
      ],
    );
  }

  Widget _buildTopBar({
    required BuildContext context,
    required VaultUiState state,
    required Source? selectedSource,
    required List<Chapter> chaptersForSource,
    required Chapter? selectedChapter,
  }) {
    final sourceDropdown = state.sources.isEmpty
        ? null
        : DropdownButtonFormField<String>(
            initialValue: selectedSource?.id,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Источник',
              isDense: true,
            ),
            items: [
              for (final src in state.sources)
                DropdownMenuItem(
                  value: src.id,
                  child: Text(src.title, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (id) {
              if (id != null) {
                ref.read(vaultControllerProvider.notifier).selectSource(id);
              }
            },
          );

    final chapterDropdown = chaptersForSource.isEmpty
        ? null
        : DropdownButtonFormField<String>(
            initialValue:
                chaptersForSource.any((c) => c.id == selectedChapter?.id)
                    ? selectedChapter?.id
                    : chaptersForSource.first.id,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Глава',
              isDense: true,
            ),
            items: [
              for (final ch in chaptersForSource)
                DropdownMenuItem(
                  value: ch.id,
                  child: Text(ch.title, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (id) {
              if (id != null) {
                ref.read(vaultControllerProvider.notifier).selectChapter(id);
              }
            },
          );

    final addSourceBtn = OutlinedButton.icon(
      onPressed: _openCreateSourceDialog,
      icon: const Icon(Icons.library_add_outlined, size: 18),
      label: const Text('Источник'),
    );
    final importPdfBtn = OutlinedButton.icon(
      key: const Key('import_pdf_btn'),
      onPressed: _openImportPdfDialog,
      icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
      label: const Text('Импорт PDF'),
    );
    final newChapterBtn = selectedSource == null
        ? null
        : OutlinedButton.icon(
            key: const Key('new_chapter_btn'),
            onPressed: () => _openCreateChapterDialog(selectedSource),
            icon: const Icon(Icons.note_add_outlined, size: 18),
            label: const Text('Новая глава'),
          );
    final importTextBtn =
        (selectedChapter == null || selectedChapter.isPdfRange)
            ? null
            : TextButton.icon(
                onPressed: () => _importIntoChapter(selectedChapter),
                icon: const Icon(Icons.upload_file_outlined, size: 18),
                label: const Text('Импорт .md/.txt'),
              );
    final paragraphChip =
        (selectedChapter == null || selectedChapter.isPdfRange)
            ? null
            : FilterChip(
                label: const Text('По абзацам'),
                selected: _paragraphFallbackMode,
                onSelected: (v) => setState(() => _paragraphFallbackMode = v),
              );

    if (!widget.isDesktop) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            if (sourceDropdown != null) ...[
              SizedBox(width: 180, child: sourceDropdown),
              const SizedBox(width: 8),
            ],
            if (chapterDropdown != null) ...[
              SizedBox(width: 200, child: chapterDropdown),
              const SizedBox(width: 8),
            ],
            addSourceBtn,
            const SizedBox(width: 8),
            importPdfBtn,
            if (newChapterBtn != null) ...[
              const SizedBox(width: 8),
              newChapterBtn,
            ],
            if (importTextBtn != null) ...[
              const SizedBox(width: 8),
              importTextBtn,
            ],
            if (paragraphChip != null) ...[
              const SizedBox(width: 8),
              paragraphChip,
            ],
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (sourceDropdown != null) SizedBox(width: 240, child: sourceDropdown),
          if (chapterDropdown != null)
            SizedBox(width: 280, child: chapterDropdown),
          addSourceBtn,
          importPdfBtn,
          ?newChapterBtn,
          ?importTextBtn,
          ?paragraphChip,
        ],
      ),
    );
  }

  Widget _buildDesktopSplit(
    BuildContext context,
    VaultUiState state,
    Chapter chapter,
    Source source,
  ) {
    final chapterCaptures = state.captures
        .where((c) => c.chapterId == chapter.id)
        .toList(growable: false);
    final printedPage = _cachedPdfPrintedPage ??
        (_cachedPdfPageNumber != null
            ? source.computePrintedPage(_cachedPdfPageNumber!)
            : null);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _inBlindClosure
              ? const SizedBox.shrink()
              : chapter.isPdfRange
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                chapter.title,
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              Text(
                                '${chapter.sourceTitle} • Статус: ${DomainLabels.chapterStatus(chapter.status)}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1),
                        Expanded(
                          child: _buildPdfPane(context, state, chapter, source),
                        ),
                      ],
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 28,
                        vertical: 22,
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 740),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                chapter.title,
                                style:
                                    Theme.of(context).textTheme.headlineSmall,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${chapter.sourceTitle} • Статус: ${DomainLabels.chapterStatus(chapter.status)}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              if (!_dismissedGuideBanner &&
                                  widget.onOpenHelp != null &&
                                  chapter.sourceId.startsWith('demo-')) ...[
                                const SizedBox(height: 12),
                                _buildOnboardingHelpBanner(context),
                              ],
                              const SizedBox(height: 18),
                              _buildReadableChapterBody(context, chapter),
                            ],
                          ),
                        ),
                      ),
                    ),
        ),
        const VerticalDivider(width: 1),
        SizedBox(
          width: 390,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildContractCard(context, chapter, chapterCaptures.length),
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Быстрый захват',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (_cachedSelection.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          _buildSelectionCacheBanner(context),
                        ],
                        const SizedBox(height: 10),
                        CaptureFormPanel(
                          chapterId: chapter.id,
                          abstractions: state.abstractions,
                          textController: _captureTextController,
                          capturedPageNumber: _cachedPdfPageNumber,
                          capturedPrintedPage: printedPage,
                          requestedKind: _requestedCaptureKind,
                          requestedKindSignal: _requestedCaptureKindSignal,
                          enabled: chapter.hasContractQuestion,
                          showPdfCleanupControls: chapter.isPdfRange,
                          onResetPage: () => setState(() {
                            _cachedPdfPageNumber = null;
                            _cachedPdfPrintedPage = null;
                          }),
                          onNavigateToInbox: widget.onNavigateToInbox,
                          onSaved: () => setState(() {
                            _cachedSelection = '';
                            _cachedPdfPageNumber = null;
                            _cachedPdfPrintedPage = null;
                          }),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                _buildChapterCapturesList(
                  context,
                  chapter,
                  source,
                  chapterCaptures,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  key: const Key('finish_chapter_btn'),
                  onPressed: chapter.hasContractQuestion
                      ? () => _openBlindClosure(chapter, state)
                      : null,
                  icon: const Icon(Icons.visibility_off_outlined),
                  label: const Text('Завершить главу (слепое закрытие)'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMobileReader(
    BuildContext context,
    VaultUiState state,
    Chapter chapter,
    Source source,
  ) {
    final chapterCaptures = state.captures
        .where((c) => c.chapterId == chapter.id)
        .toList(growable: false);

    if (chapter.isPdfRange) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: chapter.hasContractQuestion
                ? Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Контракт: ${chapter.preQuestion}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Chip(
                            label: Text('Зацепок: ${chapterCaptures.length}'),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                    ),
                  )
                : _buildContractCard(context, chapter, chapterCaptures.length),
          ),
          Expanded(
            child: _inBlindClosure
                ? const SizedBox.shrink()
                : _buildPdfPane(context, state, chapter, source),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('mobile_open_capture_btn'),
                    onPressed: chapter.hasContractQuestion
                        ? () => _openMobileCaptureSheet(
                              chapter,
                              state,
                              source: source,
                            )
                        : null,
                    icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                    label: Text('Захват (${chapterCaptures.length})'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    key: const Key('finish_chapter_btn'),
                    onPressed: chapter.hasContractQuestion
                        ? () => _openBlindClosure(chapter, state)
                        : null,
                    icon: const Icon(Icons.visibility_off_outlined, size: 18),
                    label: const Text('Завершить главу'),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildContractCard(context, chapter, chapterCaptures.length),
                const SizedBox(height: 14),
                _buildReadableChapterBody(context, chapter),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: chapter.hasContractQuestion
                      ? () => _openMobileCaptureSheet(
                            chapter,
                            state,
                            source: source,
                          )
                      : null,
                  icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                  label: Text('Захват (${chapterCaptures.length})'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  key: const Key('finish_chapter_btn'),
                  onPressed: chapter.hasContractQuestion
                      ? () => _openBlindClosure(chapter, state)
                      : null,
                  icon: const Icon(Icons.visibility_off_outlined, size: 18),
                  label: const Text('Завершить главу'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPdfPane(
    BuildContext context,
    VaultUiState state,
    Chapter chapter,
    Source source,
  ) {
    final notifier = ref.read(vaultControllerProvider.notifier);
    final resolvedPath = notifier.resolvePdfFilePath(source);
    final availability = state.pdfAvailabilityBySourceId[source.id] ??
        (resolvedPath == null
            ? PdfFileAvailability.missing
            : PdfFileAvailability.available);
    final requestedJumpPage = state.requestedPdfJump != null &&
            state.requestedPdfJump!.chapterId == chapter.id
        ? state.requestedPdfJump!.pageNumber
        : null;

    return PdfReaderPane(
      source: source,
      chapter: chapter,
      resolvedPdfPath: resolvedPath,
      availability: availability,
      requestedJumpPage: requestedJumpPage,
      onJumpConsumed: notifier.consumeRequestedPdfJump,
      onRelinkPdf: () => _relinkPdfForSource(source),
      onAcceptChecksum: () => notifier.acceptChangedPdfChecksum(source.id),
      onExtractToMarkdown: () => _extractToMarkdown(chapter),
      onTextSelectionCaptured: (selectedText, pageNumber) {
        final capturedPrinted = source.computePrintedPage(pageNumber);
        setState(() {
          _cachedSelection = selectedText;
          _cachedPdfPageNumber = pageNumber;
          _cachedPdfPrintedPage = capturedPrinted;
          _captureTextController.text = selectedText;
        });
      },
      onQuickCaptureSelection: (
        selectedText,
        pageNumber, {
        bool isDefinition = false,
      }) {
        final capturedPrinted = source.computePrintedPage(pageNumber);
        setState(() {
          _cachedSelection = selectedText;
          _cachedPdfPageNumber = pageNumber;
          _cachedPdfPrintedPage = capturedPrinted;
          _requestedCaptureKind =
              isDefinition ? CaptureKind.definition : CaptureKind.quote;
          _requestedCaptureKindSignal++;
        });
        _sendSelectionToForm(selectedText, isDefinition: isDefinition);
      },
      onInsertPageText: (text, pageNumber) {
        final capturedPrinted = source.computePrintedPage(pageNumber);
        setState(() {
          _cachedSelection = text;
          _cachedPdfPageNumber = pageNumber;
          _cachedPdfPrintedPage = capturedPrinted;
          _captureTextController.text = text;
        });
        if (!widget.isDesktop) {
          _openMobileCaptureSheet(chapter, state, source: source);
        } else {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(
                  'Текст стр. $pageNumber перенесён в форму захвата.',
                ),
                duration: const Duration(seconds: 2),
              ),
            );
        }
      },
    );
  }

  /// Renders either a single [SelectableText] (never nested inside SelectionArea)
  /// or paragraph cards with quick-capture fallback buttons.
  Widget _buildReadableChapterBody(BuildContext context, Chapter chapter) {
    final text = chapter.body.trim();
    if (text.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            'Текст главы пока пуст. Нажмите «Импорт .md/.txt» вверху или вставьте текст при редактировании.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      );
    }

    if (_paragraphFallbackMode) {
      final paragraphs = text
          .split(RegExp(r'\n\s*\n'))
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .toList(growable: false);

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final para in paragraphs)
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        para,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Взять абзац в форму захвата',
                      icon: const Icon(Icons.bookmark_add_outlined),
                      onPressed: () => _sendSelectionToForm(para),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    }

    return SelectableText(
      text,
      style: Theme.of(context).textTheme.bodyLarge,
      onSelectionChanged: (selection, cause) {
        if (selection.isValid && !selection.isCollapsed) {
          final fragment = selection.textInside(text).trim();
          if (fragment.isNotEmpty && fragment != _cachedSelection) {
            setState(() => _cachedSelection = fragment);
          }
        }
      },
      contextMenuBuilder: (ctx, editableTextState) {
        final items = List<ContextMenuButtonItem>.from(
          editableTextState.contextMenuButtonItems,
        );
        final value = editableTextState.textEditingValue;
        final selected = value.selection.isValid && !value.selection.isCollapsed
            ? value.selection.textInside(value.text)
            : '';

        if (selected.trim().isNotEmpty) {
          items.insert(
            0,
            ContextMenuButtonItem(
              label: 'Сохранить как определение',
              onPressed: () {
                ContextMenuController.removeAny();
                _sendSelectionToForm(selected, isDefinition: true);
              },
            ),
          );
          items.insert(
            0,
            ContextMenuButtonItem(
              label: 'Сохранить как цитату',
              onPressed: () {
                ContextMenuController.removeAny();
                _sendSelectionToForm(selected);
              },
            ),
          );
        }

        return AdaptiveTextSelectionToolbar.buttonItems(
          anchors: editableTextState.contextMenuAnchors,
          buttonItems: items,
        );
      },
    );
  }

  Widget _buildContractCard(
    BuildContext context,
    Chapter chapter,
    int captureCount,
  ) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Контракт главы', style: theme.textTheme.titleMedium),
                Chip(label: Text('Зацепок: $captureCount')),
              ],
            ),
            const SizedBox(height: 8),
            if (!chapter.hasContractQuestion) ...[
              Text(
                'Вопрос контракта был отложен при пакетном импорте. Задайте его перед захватом и закрытием главы:',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.secondary,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('deferred_contract_question_field'),
                controller: _deferredContractQuestionController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Вопрос к главе до чтения *',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _deferredContractGuessController,
                decoration: const InputDecoration(
                  labelText: 'Гипотеза (опционально)',
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Flexible(child: Text('Уверенность (1–5):')),
                  Expanded(
                    child: Slider(
                      value: _deferredConfidence.toDouble(),
                      min: 1,
                      max: 5,
                      divisions: 4,
                      label: '$_deferredConfidence',
                      onChanged: (v) =>
                          setState(() => _deferredConfidence = v.round()),
                    ),
                  ),
                  Text('$_deferredConfidence/5'),
                ],
              ),
              const SizedBox(height: 4),
              FilledButton(
                key: const Key('save_deferred_contract_btn'),
                onPressed: _savingDeferredContract
                    ? null
                    : () => _saveDeferredContract(chapter),
                child: const Text('Сохранить контракт главы'),
              ),
            ] else ...[
              Text(chapter.preQuestion),
              if (chapter.preGuess != null &&
                  chapter.preGuess!.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  'Гипотеза (${chapter.confidenceBefore}/5): ${chapter.preGuess}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildChapterCapturesList(
    BuildContext context,
    Chapter chapter,
    Source source,
    List<Capture> captures,
  ) {
    if (captures.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Text(
            chapter.isPdfRange
                ? 'Пока нет зацепок. Выделите фрагмент в PDF или нажмите «Вставить весь текст страницы».'
                : 'Пока нет зацепок в этой главе. Выделите мысль в тексте или включите режим «По абзацам».',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Зацепки главы (${captures.length})',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final cap in captures)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${DomainLabels.captureKind(cap.kind)} • ${cap.marginCue}',
                          style:
                              Theme.of(context).textTheme.labelMedium?.copyWith(
                                    color: Theme.of(context).colorScheme.primary,
                                  ),
                        ),
                        if (cap.pageNumber != null)
                          ActionChip(
                            label: Text(
                              'стр. ${cap.printedPage ?? source.computePrintedPage(cap.pageNumber!) ?? cap.pageNumber}',
                            ),
                            visualDensity: VisualDensity.compact,
                            tooltip: 'PDF стр. ${cap.pageNumber}',
                            onPressed: chapter.isPdfRange
                                ? () => ref
                                    .read(vaultControllerProvider.notifier)
                                    .requestJumpToPdfPage(
                                      chapterId: chapter.id,
                                      pageNumber: cap.pageNumber!,
                                    )
                                : null,
                          ),
                      ],
                    ),
                    Text(
                      cap.text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(
    BuildContext context, {
    required String title,
    required String subtitle,
    required String actionLabel,
    required VoidCallback onAction,
    String? secondaryActionLabel,
    VoidCallback? onSecondaryAction,
  }) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: onAction,
                    child: Text(actionLabel),
                  ),
                  if (secondaryActionLabel != null && onSecondaryAction != null)
                    OutlinedButton.icon(
                      key: const Key('empty_import_pdf_btn'),
                      onPressed: onSecondaryAction,
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                      label: Text(secondaryActionLabel),
                    ),
                ],
              ),
              if (!_dismissedGuideBanner && widget.onOpenHelp != null) ...[
                const SizedBox(height: 10),
                TextButton.icon(
                  onPressed: widget.onOpenHelp,
                  icon: const Icon(Icons.help_outline, size: 18),
                  label: const Text('Как это работает — инструкция'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOnboardingHelpBanner(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.primaryContainer.withValues(alpha: 0.35),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: LayoutBuilder(
          builder: (ctx, constraints) {
            const labelRow = Row(
              children: [
                Icon(Icons.lightbulb_outline, size: 18),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Подсказка: цикл активного чтения за 6 шагов'),
                ),
              ],
            );
            final actionControls = Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              runSpacing: 4,
              children: [
                TextButton(
                  key: const Key('onboarding_help_link_btn'),
                  onPressed: widget.onOpenHelp,
                  child: const Text('Инструкция'),
                ),
                IconButton(
                  tooltip: 'Скрыть подсказку',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () =>
                      setState(() => _dismissedGuideBanner = true),
                ),
              ],
            );
            if (constraints.maxWidth >= 460) {
              return Row(
                children: [
                  const Expanded(child: labelRow),
                  const SizedBox(width: 8),
                  actionControls,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                labelRow,
                Align(
                  alignment: Alignment.centerRight,
                  child: actionControls,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildSelectionCacheBanner(BuildContext context) {
    final theme = Theme.of(context);
    final runes = _cachedSelection.runes.toList(growable: false);
    final preview = runes.length > 48
        ? '${String.fromCharCodes(runes.take(48))}…'
        : _cachedSelection;
    final pageLabel = _cachedPdfPageNumber != null
        ? ' (PDF стр. $_cachedPdfPageNumber${_cachedPdfPrintedPage != null ? ', кн. $_cachedPdfPrintedPage' : ''})'
        : '';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Выделено$pageLabel: «$preview»',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            children: [
              ActionChip(
                key: const Key('insert_cached_selection_btn'),
                label: const Text('Вставить фрагмент'),
                onPressed: () {
                  _captureTextController.text = _cachedSelection;
                },
              ),
              ActionChip(
                key: const Key('clear_cached_selection_btn'),
                label: const Text('Сбросить'),
                onPressed: () => setState(() {
                  _cachedSelection = '';
                  _cachedPdfPageNumber = null;
                  _cachedPdfPrintedPage = null;
                }),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
