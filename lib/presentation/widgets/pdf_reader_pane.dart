import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../data/pdf/pdf_font_fallback_resolver.dart';
import '../../data/pdf/pdf_vault_storage.dart';
import '../../domain/entities/chapter.dart';
import '../../domain/entities/source.dart';
import '../../domain/pdf/pdf_page_diagnostics.dart';
import '../../domain/pdf/pdf_text_cleanup.dart';
import '../../domain/repositories/pdf_document_service.dart';
import '../state/providers.dart';
import '../theme/domain_labels.dart';

/// Viewing mode inside [PdfReaderPane]: native PDF canvas vs clean extracted text.
enum PdfPaneViewMode {
  pdf,
  text,
}

/// Encapsulates PDF rendering (with system/fallback fonts), page navigation, zoom,
/// text selection capture, fallback text reader mode, in-document search, and
/// pure-Dart page text-layer diagnostics.
class PdfReaderPane extends ConsumerStatefulWidget {
  const PdfReaderPane({
    super.key,
    required this.source,
    required this.chapter,
    required this.resolvedPdfPath,
    required this.availability,
    this.requestedJumpPage,
    this.onJumpConsumed,
    required this.onRelinkPdf,
    required this.onAcceptChecksum,
    required this.onExtractToMarkdown,
    required this.onTextSelectionCaptured,
    required this.onInsertPageText,
    this.onQuickCaptureSelection,
  });

  final Source source;
  final Chapter chapter;
  final String? resolvedPdfPath;
  final PdfFileAvailability availability;
  final int? requestedJumpPage;
  final VoidCallback? onJumpConsumed;
  final VoidCallback onRelinkPdf;
  final VoidCallback onAcceptChecksum;
  final VoidCallback onExtractToMarkdown;
  final void Function(String selectedText, int pageNumber)
      onTextSelectionCaptured;
  final void Function(String cleanedOrRawText, int pageNumber)
      onInsertPageText;
  final void Function(
    String selectedText,
    int pageNumber, {
    bool isDefinition,
  })? onQuickCaptureSelection;

  @override
  ConsumerState<PdfReaderPane> createState() => _PdfReaderPaneState();
}

class _PdfReaderPaneState extends ConsumerState<PdfReaderPane> {
  final _viewerController = PdfViewerController();
  late final PdfTextSearcher _textSearcher;
  final _pageInputController = TextEditingController();
  final _searchQueryController = TextEditingController();

  int _currentPage = 1;
  int _totalPages = 1;
  bool _viewerReady = false;
  int? _pendingJumpPage;

  PdfPaneViewMode _viewMode = PdfPaneViewMode.pdf;
  bool _showDiagnostics = false;
  bool _showSearchBar = false;
  bool _showCleanedPreview = true;
  bool _mergeHyphenations = true;
  bool _repairLatin1Mojibake = false;

  int _diagnosticsGeneration = 0;
  PdfExtractedPageText? _currentPageExtracted;
  PdfPageDiagnosticReport? _currentPageReport;
  bool _loadingPageText = false;
  bool _buildingBookReport = false;
  bool _viewerFontsPrepared = false;
  int _seenExternalFontRevision = 0;
  bool _listeningExternalFonts = false;

  @override
  void initState() {
    super.initState();
    _textSearcher = PdfTextSearcher(_viewerController)..addListener(_onSearchChanged);
    _totalPages = widget.source.pdfPageCount ?? widget.chapter.pageEnd ?? 1;
    _currentPage =
        (widget.requestedJumpPage ?? widget.chapter.pageStart ?? 1).clamp(
      1,
      _totalPages,
    );
    _pendingJumpPage = widget.requestedJumpPage ?? widget.chapter.pageStart;
    _pageInputController.text = '$_currentPage';
    _prepareViewerFonts();
    _loadCurrentPageDiagnostics();
  }

  void _prepareViewerFonts() {
    if (ref.read(pdfViewerFactoryProvider) != null ||
        ref.read(pdfFontManagerProvider) == null) {
      _viewerFontsPrepared = true;
      return;
    }
    final appFonts = AppPdfFontManager.instance;
    if (!_listeningExternalFonts) {
      _seenExternalFontRevision = appFonts.externalFontRevision.value;
      appFonts.externalFontRevision.addListener(_onExternalFontsRegistered);
      _listeningExternalFonts = true;
    }
    if (appFonts.isStandardFontsWarmed) {
      _viewerFontsPrepared = true;
      return;
    }
    unawaited(
      appFonts.ensureStandardFontsWarmed().then((_) {
        if (!mounted) return;
        setState(() => _viewerFontsPrepared = true);
      }),
    );
  }

  void _onExternalFontsRegistered() {
    if (!mounted || !_viewerReady || !_viewerController.isReady) return;
    final currentRevision = AppPdfFontManager.instance.externalFontRevision.value;
    if (currentRevision <= _seenExternalFontRevision) return;
    _seenExternalFontRevision = currentRevision;
    _pendingJumpPage = _currentPage;
    unawaited(
      _viewerController.documentRef.resolveListenable().load(forceReload: true),
    );
  }

  @override
  void didUpdateWidget(covariant PdfReaderPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    final fileChanged = widget.resolvedPdfPath != oldWidget.resolvedPdfPath ||
        widget.source.id != oldWidget.source.id;
    final chapterChanged = widget.chapter.id != oldWidget.chapter.id;

    if (fileChanged) {
      _viewerReady = false;
      _totalPages = widget.source.pdfPageCount ?? widget.chapter.pageEnd ?? 1;
      _textSearcher.resetTextSearch();
      _repairLatin1Mojibake = false;
    }

    if (chapterChanged && !fileChanged) {
      _repairLatin1Mojibake = false;
    }

    if (widget.requestedJumpPage != null &&
        widget.requestedJumpPage != oldWidget.requestedJumpPage) {
      _jumpOrQueuePage(widget.requestedJumpPage!, consumeJump: true);
    } else if (chapterChanged || fileChanged) {
      _diagnosticsGeneration++;
      final target = widget.requestedJumpPage ?? widget.chapter.pageStart ?? 1;
      _jumpOrQueuePage(
        target,
        consumeJump: widget.requestedJumpPage != null,
      );
    }
  }

  @override
  void dispose() {
    if (_listeningExternalFonts) {
      AppPdfFontManager.instance.externalFontRevision.removeListener(
        _onExternalFontsRegistered,
      );
    }
    _textSearcher.removeListener(_onSearchChanged);
    _textSearcher.dispose();
    _pageInputController.dispose();
    _searchQueryController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _jumpOrQueuePage(int rawPage, {required bool consumeJump}) {
    final target = rawPage.clamp(1, _totalPages > 0 ? _totalPages : 1);
    setState(() {
      _currentPage = target;
      _pageInputController.text = '$target';
      _pendingJumpPage = target;
    });
    _loadCurrentPageDiagnostics();

    if (_viewerReady && _viewerController.isReady) {
      _viewerController.goToPage(pageNumber: target);
      _pendingJumpPage = null;
      if (consumeJump) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onJumpConsumed?.call();
        });
      }
    }
  }

  Future<void> _handleViewerReady(
    PdfDocument document,
    PdfViewerController controller,
  ) async {
    _viewerReady = true;
    if (_listeningExternalFonts) {
      final currentRevision =
          AppPdfFontManager.instance.externalFontRevision.value;
      if (currentRevision > _seenExternalFontRevision) {
        _seenExternalFontRevision = currentRevision;
        _pendingJumpPage = _currentPage;
        unawaited(
          controller.documentRef.resolveListenable().load(forceReload: true),
        );
        return;
      }
    }
    final docPages = document.pages.length;
    // On font-triggered document reloads, _pendingJumpPage is null so we stay
    // on _currentPage instead of resetting back to chapter.pageStart.
    final explicitJump = _pendingJumpPage ?? widget.requestedJumpPage;
    final target = (explicitJump ?? _currentPage).clamp(
      1,
      docPages > 0 ? docPages : 1,
    );
    _pendingJumpPage = null;

    if (mounted) {
      setState(() {
        _totalPages = docPages > 0 ? docPages : _totalPages;
        _currentPage = target;
        _pageInputController.text = '$target';
      });
    }

    if (docPages > 0 && controller.pageNumber != target) {
      await controller.goToPage(pageNumber: target);
    }
    if (widget.requestedJumpPage != null && mounted) {
      widget.onJumpConsumed?.call();
    }
    await _loadCurrentPageDiagnostics();
  }

  void _handlePageChanged(int? pageNumber) {
    if (pageNumber == null || pageNumber == _currentPage) {
      return;
    }
    setState(() {
      _currentPage = pageNumber;
      _pageInputController.text = '$pageNumber';
    });
    _loadCurrentPageDiagnostics();
  }

  Future<void> _loadCurrentPageDiagnostics() async {
    final pdfPath = widget.resolvedPdfPath;
    if (pdfPath == null ||
        widget.availability == PdfFileAvailability.missing ||
        widget.availability == PdfFileAvailability.notApplicable) {
      return;
    }
    final requestedPage = _currentPage;
    final generation = ++_diagnosticsGeneration;
    setState(() => _loadingPageText = true);
    try {
      final extracted = await ref
          .read(vaultControllerProvider.notifier)
          .extractPdfPageText(pdfPath, requestedPage);
      if (!mounted ||
          generation != _diagnosticsGeneration ||
          requestedPage != _currentPage) {
        return;
      }
      final cleanup = const PdfTextCleanup().clean(
        extracted.rawText,
        mergeHyphenations: _mergeHyphenations,
        repairLatin1Mojibake: _repairLatin1Mojibake,
      );
      final report = const PdfPageDiagnostics().analyzePage(
        pageNumber: extracted.pageNumber,
        rawText: extracted.rawText,
        cleanedText: cleanup.cleanedText,
        imageCount: extracted.imageCount,
        hasTextLayer: extracted.hasTextLayer,
        unresolvedFonts: extracted.unresolvedFonts,
      );
      setState(() {
        _currentPageExtracted = extracted;
        _currentPageReport = report;
        _loadingPageText = false;
      });
    } catch (_) {
      if (!mounted || generation != _diagnosticsGeneration) return;
      setState(() => _loadingPageText = false);
    }
  }

  void _reanalyzeCachedPageText() {
    final extracted = _currentPageExtracted;
    if (extracted == null) return;
    final cleaned = const PdfTextCleanup().clean(
      extracted.rawText,
      mergeHyphenations: _mergeHyphenations,
      repairLatin1Mojibake: _repairLatin1Mojibake,
    );
    final report = const PdfPageDiagnostics().analyzePage(
      pageNumber: extracted.pageNumber,
      rawText: extracted.rawText,
      cleanedText: cleaned.cleanedText,
      imageCount: extracted.imageCount,
      hasTextLayer: extracted.hasTextLayer,
      unresolvedFonts: extracted.unresolvedFonts,
    );
    setState(() => _currentPageReport = report);
  }

  String _resolveDisplayText(PdfExtractedPageText? extracted) {
    if (extracted == null) return '';
    if (!_showCleanedPreview) {
      return _repairLatin1Mojibake
          ? PdfTextCleanup.repairLatin1AsCp1251(extracted.rawText)
          : extracted.rawText;
    }
    return const PdfTextCleanup()
        .clean(
          extracted.rawText,
          mergeHyphenations: _mergeHyphenations,
          repairLatin1Mojibake: _repairLatin1Mojibake,
        )
        .cleanedText;
  }

  Future<void> _copyBookDiagnosticReport() async {
    final pdfPath = widget.resolvedPdfPath;
    if (pdfPath == null || widget.availability == PdfFileAvailability.missing) {
      return;
    }
    setState(() => _buildingBookReport = true);
    try {
      final samplePages = PdfPageDiagnostics.pickSamplePages(
        totalPages: _totalPages,
        startPage: 1,
        endPage: _totalPages,
        sampleLimit: 10,
      );
      final extracted = await ref
          .read(vaultControllerProvider.notifier)
          .extractSampledPdfPages(pdfPath, samplePages);
      final bookReport = const PdfPageDiagnostics().buildBookDiagnosticReport(
        title: widget.source.title,
        totalPages: _totalPages,
        extractedPages: extracted,
      );
      await Clipboard.setData(ClipboardData(text: bookReport.markdownReport));
      if (!mounted) return;
      setState(() => _buildingBookReport = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Отчёт по ${bookReport.sampledPages.length} стр. скопирован в буфер обмена.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _buildingBookReport = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ошибка построения отчёта: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pdfPath = widget.resolvedPdfPath;

    if (widget.availability == PdfFileAvailability.missing || pdfPath == null) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Card(
            margin: const EdgeInsets.all(20),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.link_off,
                    size: 40,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'PDF-файл не найден',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Файл ${pdfPath ?? '(не задан)'} перемещён или удалён. Все ваши главы и зацепки полностью сохранены.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    key: const Key('relink_pdf_btn'),
                    onPressed: widget.onRelinkPdf,
                    icon: const Icon(Icons.folder_open),
                    label: const Text('Перепривязать PDF'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final printedPage = widget.source.computePrintedPage(_currentPage);
    final rangeStart = widget.chapter.pageStart;
    final rangeEnd = widget.chapter.pageEnd;
    final viewerFactory = ref.watch(pdfViewerFactoryProvider);
    final viewerFontManager = ref.watch(pdfFontManagerProvider);
    final report = _currentPageReport;

    return LayoutBuilder(
      builder: (context, constraints) {
        final hasFiniteHeight = constraints.hasBoundedHeight;
        final double maxHeaderHeight = !hasFiniteHeight
            ? double.infinity
            : constraints.maxHeight > 320
                ? constraints.maxHeight - 160
                : math.max(48.0, constraints.maxHeight * 0.65);

        final headerColumn = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.availability == PdfFileAvailability.checksumMismatch)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                color: theme.colorScheme.secondary.withValues(alpha: 0.14),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Icon(Icons.warning_amber_rounded, size: 18),
                    const Text(
                      'Контрольная сумма SHA-256 PDF изменилась — страницы могли сместиться.',
                    ),
                    TextButton(
                      onPressed: widget.onAcceptChecksum,
                      child: const Text('Обновить сумму'),
                    ),
                    OutlinedButton(
                      onPressed: widget.onRelinkPdf,
                      child: const Text('Перепривязать PDF'),
                    ),
                  ],
                ),
              ),
            _buildToolbar(
              context: context,
              printedPage: printedPage,
              rangeStart: rangeStart,
              rangeEnd: rangeEnd,
            ),
            if (_showSearchBar && _viewMode == PdfPaneViewMode.pdf)
              _buildSearchBar(context),
            if (_showDiagnostics) _buildDiagnosticsPanel(context),
            if (report?.isLikelyScan == true)
              Container(
                key: const Key('pdf_scan_warning_banner'),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                color: theme.colorScheme.secondary.withValues(alpha: 0.14),
                child: Row(
                  children: [
                    Icon(
                      Icons.document_scanner_outlined,
                      size: 18,
                      color: theme.colorScheme.secondary,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Похоже на скан, титульную или пустую страницу без текстового слоя — введите цитату вручную или перейдите к другой странице.',
                      ),
                    ),
                  ],
                ),
              ),
            if (report?.status == PdfLayerStatus.garbled)
              Container(
                key: const Key('pdf_garbled_warning_banner'),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                color: theme.colorScheme.errorContainer.withValues(alpha: 0.55),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(
                      Icons.text_fields_rounded,
                      size: 18,
                      color: theme.colorScheme.error,
                    ),
                    const Text(
                      'Похоже на повреждённую кодировку на этой странице.',
                    ),
                    if (_viewMode != PdfPaneViewMode.text)
                      TextButton(
                        key: const Key('open_pdf_text_mode_from_garbled_btn'),
                        onPressed: () =>
                            setState(() => _viewMode = PdfPaneViewMode.text),
                        child: const Text('Открыть режим «Текст»'),
                      ),
                  ],
                ),
              ),
            if (report?.hasUnresolvedFonts == true)
              Container(
                key: const Key('pdf_unresolved_fonts_banner'),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                color: theme.colorScheme.secondary.withValues(alpha: 0.14),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(
                      Icons.font_download_off_outlined,
                      size: 18,
                      color: theme.colorScheme.secondary,
                    ),
                    Text(
                      'Не найдены системные шрифты: ${report!.unresolvedFonts.join(', ')} — возможны пропуски символов на странице.',
                    ),
                    if (_viewMode != PdfPaneViewMode.text)
                      TextButton(
                        key: const Key('open_pdf_text_mode_from_fonts_btn'),
                        onPressed: () =>
                            setState(() => _viewMode = PdfPaneViewMode.text),
                        child: const Text('Открыть режим «Текст»'),
                      ),
                  ],
                ),
              ),
          ],
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hasFiniteHeight)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeaderHeight),
                child: SingleChildScrollView(
                  child: headerColumn,
                ),
              )
            else
              headerColumn,
            const Divider(height: 1),
            Expanded(
              child: _viewMode == PdfPaneViewMode.text
                  ? _buildTextFallbackView(context)
                  : viewerFactory != null
                      ? viewerFactory(
                          context,
                          pdfPath,
                          _viewerController,
                          _buildViewerParams(),
                          _pendingJumpPage ?? _currentPage,
                        )
                      : !_viewerFontsPrepared
                          ? const Center(child: CircularProgressIndicator())
                          : PdfViewer.file(
                              pdfPath,
                              key: ValueKey('${widget.source.id}:$pdfPath'),
                              controller: _viewerController,
                              fontManager: viewerFontManager,
                              initialPageNumber:
                                  _pendingJumpPage ?? _currentPage,
                              params: _buildViewerParams(),
                            ),
            ),
          ],
        );
      },
    );
  }

  PdfViewerParams _buildViewerParams() {
    return PdfViewerParams(
      pagePaintCallbacks: [
        _textSearcher.pageTextMatchPaintCallback,
      ],
      onViewerReady: _handleViewerReady,
      onPageChanged: _handlePageChanged,
      textSelectionParams: PdfTextSelectionParams(
        enabled: true,
        onTextSelectionChange: (selection) async {
          if (!selection.hasSelectedText) {
            return;
          }
          final text = (await selection.getSelectedText()).trim();
          if (text.isEmpty || !mounted) {
            return;
          }
          var pageNum = _currentPage;
          final ranges = await selection.getSelectedTextRanges();
          if (ranges.isNotEmpty) {
            pageNum = ranges.first.pageNumber;
          }
          if (mounted) {
            widget.onTextSelectionCaptured(text, pageNum);
          }
        },
      ),
    );
  }

  Widget _buildToolbar({
    required BuildContext context,
    required int? printedPage,
    required int? rangeStart,
    required int? rangeEnd,
  }) {
    final theme = Theme.of(context);
    final extracted = _currentPageExtracted;
    final displayText = _resolveDisplayText(extracted);
    final canInsertWholePage = _currentPageReport != null &&
        !_currentPageReport!.isLikelyScan &&
        extracted != null &&
        displayText.trim().isNotEmpty;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SegmentedButton<PdfPaneViewMode>(
            key: const Key('pdf_view_mode_toggle'),
            showSelectedIcon: false,
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            segments: const [
              ButtonSegment(
                value: PdfPaneViewMode.pdf,
                label: Text('PDF'),
                icon: Icon(Icons.picture_as_pdf_outlined, size: 15),
              ),
              ButtonSegment(
                value: PdfPaneViewMode.text,
                label: Text('Текст'),
                icon: Icon(Icons.article_outlined, size: 15),
              ),
            ],
            selected: {_viewMode},
            onSelectionChanged: (set) =>
                setState(() => _viewMode = set.first),
          ),
          IconButton(
            tooltip: 'Предыдущая страница',
            icon: const Icon(Icons.chevron_left),
            onPressed: _currentPage > 1
                ? () => _jumpOrQueuePage(_currentPage - 1, consumeJump: false)
                : null,
          ),
          SizedBox(
            width: 58,
            child: TextField(
              key: const Key('pdf_page_input'),
              controller: _pageInputController,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              ),
              onSubmitted: (val) {
                final parsed = int.tryParse(val.trim());
                if (parsed != null) {
                  _jumpOrQueuePage(parsed, consumeJump: false);
                }
              },
            ),
          ),
          Text(
            '/ $_totalPages${printedPage != null ? ' (кн. $printedPage)' : ''}',
            style: theme.textTheme.bodySmall,
          ),
          IconButton(
            tooltip: 'Следующая страница',
            icon: const Icon(Icons.chevron_right),
            onPressed: _currentPage < _totalPages
                ? () => _jumpOrQueuePage(_currentPage + 1, consumeJump: false)
                : null,
          ),
          if (rangeStart != null && rangeEnd != null)
            ActionChip(
              label: Text('Глава: стр. $rangeStart–$rangeEnd'),
              onPressed: () =>
                  _jumpOrQueuePage(rangeStart, consumeJump: false),
            ),
          if (_viewMode == PdfPaneViewMode.pdf) ...[
            IconButton(
              tooltip: 'Уменьшить масштаб',
              icon: const Icon(Icons.zoom_out),
              onPressed: _viewerReady && _viewerController.isReady
                  ? () => _viewerController.zoomDown()
                  : null,
            ),
            IconButton(
              tooltip: 'Увеличить масштаб',
              icon: const Icon(Icons.zoom_in),
              onPressed: _viewerReady && _viewerController.isReady
                  ? () => _viewerController.zoomUp()
                  : null,
            ),
            TextButton(
              onPressed: _viewerReady && _viewerController.isReady
                  ? () {
                      final fits = _viewerController.calcFitZoomMatrices();
                      if (fits.isNotEmpty) {
                        _viewerController.goTo(fits.first.matrix);
                      }
                    }
                  : null,
              child: const Text('По ширине'),
            ),
          ],
          FilterChip(
            key: const Key('pdf_diagnostics_toggle_btn'),
            label: const Text('Диагностика'),
            selected: _showDiagnostics,
            onSelected: (v) => setState(() => _showDiagnostics = v),
          ),
          if (_viewMode == PdfPaneViewMode.pdf)
            FilterChip(
              key: const Key('pdf_search_toggle_btn'),
              label: const Text('Поиск'),
              selected: _showSearchBar,
              onSelected: (v) => setState(() => _showSearchBar = v),
            ),
          if (canInsertWholePage)
            OutlinedButton.icon(
              key: const Key('insert_full_pdf_page_text_btn'),
              onPressed: () =>
                  widget.onInsertPageText(displayText, _currentPage),
              icon: const Icon(Icons.playlist_add, size: 16),
              label: const Text('Вставить весь текст страницы'),
            ),
          TextButton.icon(
            key: const Key('extract_pdf_to_md_btn'),
            onPressed: widget.onExtractToMarkdown,
            icon: const Icon(Icons.description_outlined, size: 16),
            label: const Text('Извлечь в MD-главу'),
          ),
        ],
      ),
    );
  }

  Widget _buildTextFallbackView(BuildContext context) {
    final theme = Theme.of(context);
    final extracted = _currentPageExtracted;
    final report = _currentPageReport;
    final displayText = _resolveDisplayText(extracted);
    final showMojibakeChip =
        (report?.looksLikeLatin1Mojibake ?? false) || _repairLatin1Mojibake;

    if (_loadingPageText && extracted == null) {
      return const Center(child: CircularProgressIndicator());
    }

    return Column(
      key: const Key('pdf_text_fallback_view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ChoiceChip(
                label: const Text('Очищенный текст'),
                selected: _showCleanedPreview,
                onSelected: (_) => setState(() => _showCleanedPreview = true),
              ),
              ChoiceChip(
                label: const Text('Сырой текст'),
                selected: !_showCleanedPreview,
                onSelected: (_) => setState(() => _showCleanedPreview = false),
              ),
              FilterChip(
                label: const Text('Склеивать переносы'),
                selected: _mergeHyphenations,
                onSelected: (v) {
                  setState(() => _mergeHyphenations = v);
                  _reanalyzeCachedPageText();
                },
              ),
              if (showMojibakeChip)
                FilterChip(
                  key: const Key('pdf_repair_cp1251_chip'),
                  label: const Text('Исправить кодировку CP1251'),
                  selected: _repairLatin1Mojibake,
                  onSelected: (v) {
                    setState(() => _repairLatin1Mojibake = v);
                    _reanalyzeCachedPageText();
                  },
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 740),
                child: displayText.trim().isEmpty
                    ? Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            'На этой странице нет извлекаемого текстового слоя (пустая страница или скан). Переключитесь в «PDF» или введите цитату вручную.',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      )
                    : Card(
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: SelectableText(
                            displayText,
                            key: const Key('pdf_fallback_selectable_text'),
                            style: theme.textTheme.bodyLarge
                                ?.copyWith(height: 1.6),
                            onSelectionChanged: (selection, cause) {
                              if (selection.isValid && !selection.isCollapsed) {
                                final fragment =
                                    selection.textInside(displayText).trim();
                                if (fragment.isNotEmpty) {
                                  widget.onTextSelectionCaptured(
                                    fragment,
                                    _currentPage,
                                  );
                                }
                              }
                            },
                            contextMenuBuilder: (ctx, editableTextState) {
                              final items = List<ContextMenuButtonItem>.from(
                                editableTextState.contextMenuButtonItems,
                              );
                              final value = editableTextState.textEditingValue;
                              final selected = value.selection.isValid &&
                                      !value.selection.isCollapsed
                                  ? value.selection
                                      .textInside(value.text)
                                      .trim()
                                  : '';
                              if (selected.isNotEmpty) {
                                items.insert(
                                  0,
                                  ContextMenuButtonItem(
                                    label: 'Сохранить как определение',
                                    onPressed: () {
                                      ContextMenuController.removeAny();
                                      if (widget.onQuickCaptureSelection !=
                                          null) {
                                        widget.onQuickCaptureSelection!(
                                          selected,
                                          _currentPage,
                                          isDefinition: true,
                                        );
                                      } else {
                                        widget.onTextSelectionCaptured(
                                          selected,
                                          _currentPage,
                                        );
                                      }
                                    },
                                  ),
                                );
                                items.insert(
                                  0,
                                  ContextMenuButtonItem(
                                    label: 'Сохранить как цитату',
                                    onPressed: () {
                                      ContextMenuController.removeAny();
                                      if (widget.onQuickCaptureSelection !=
                                          null) {
                                        widget.onQuickCaptureSelection!(
                                          selected,
                                          _currentPage,
                                          isDefinition: false,
                                        );
                                      } else {
                                        widget.onTextSelectionCaptured(
                                          selected,
                                          _currentPage,
                                        );
                                      }
                                    },
                                  ),
                                );
                              }
                              return AdaptiveTextSelectionToolbar.buttonItems(
                                anchors: editableTextState.contextMenuAnchors,
                                buttonItems: items,
                              );
                            },
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    final totalMatches = _textSearcher.matches.length;
    final idx = _textSearcher.currentIndex;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 240,
            child: TextField(
              key: const Key('pdf_search_field'),
              controller: _searchQueryController,
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'Найти в текущем PDF...',
              ),
              onSubmitted: (q) => _textSearcher.startTextSearch(
                q.trim(),
                searchImmediately: true,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Предыдущее совпадение',
            icon: const Icon(Icons.keyboard_arrow_up),
            onPressed:
                totalMatches > 0 ? () => _textSearcher.goToPrevMatch() : null,
          ),
          IconButton(
            tooltip: 'Следующее совпадение',
            icon: const Icon(Icons.keyboard_arrow_down),
            onPressed:
                totalMatches > 0 ? () => _textSearcher.goToNextMatch() : null,
          ),
          Text(
            idx != null && totalMatches > 0
                ? '${idx + 1} / $totalMatches'
                : 'Совпадений: $totalMatches',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          TextButton(
            onPressed: () {
              _searchQueryController.clear();
              _textSearcher.resetTextSearch();
            },
            child: const Text('Сбросить'),
          ),
        ],
      ),
    );
  }

  Widget _buildDiagnosticsPanel(BuildContext context) {
    final theme = Theme.of(context);
    final report = _currentPageReport;
    final extracted = _currentPageExtracted;

    final cleanupResult = extracted == null
        ? null
        : const PdfTextCleanup().clean(
            extracted.rawText,
            mergeHyphenations: _mergeHyphenations,
            repairLatin1Mojibake: _repairLatin1Mojibake,
          );
    final previewText = _resolveDisplayText(extracted);

    return Container(
      key: const Key('pdf_diagnostics_panel'),
      padding: const EdgeInsets.all(12),
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (report != null)
                Chip(label: Text(DomainLabels.pdfLayerStatus(report.status))),
              if (report != null)
                Text(
                  'Символов: ${report.charCount} • Слов: ${report.wordCount} • Переносов: ${report.hyphenBreakCount} • Битых/PUA: ${report.replacementCharCount} • Кир./Лат.: ${(report.cyrillicRatio * 100).round()}% / ${(report.latinRatio * 100).round()}%',
                  style: theme.textTheme.bodySmall,
                ),
              if (_loadingPageText)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ChoiceChip(
                label: const Text('Очищенный текст'),
                selected: _showCleanedPreview,
                onSelected: (_) => setState(() => _showCleanedPreview = true),
              ),
              ChoiceChip(
                label: const Text('Сырой текст'),
                selected: !_showCleanedPreview,
                onSelected: (_) => setState(() => _showCleanedPreview = false),
              ),
              FilterChip(
                label: const Text('Склеивать переносы'),
                selected: _mergeHyphenations,
                onSelected: (v) {
                  setState(() => _mergeHyphenations = v);
                  _reanalyzeCachedPageText();
                },
              ),
              OutlinedButton.icon(
                key: const Key('copy_book_diagnostic_report_btn'),
                onPressed:
                    _buildingBookReport ? null : _copyBookDiagnosticReport,
                icon: const Icon(Icons.copy_all, size: 16),
                label: const Text('Отчёт по книге → в буфер'),
              ),
            ],
          ),
          if (cleanupResult != null) ...[
            const SizedBox(height: 6),
            Text(
              'Исправлений очистки: переносы=${cleanupResult.hyphenBreaksFixed}, лигатуры=${cleanupResult.ligaturesFixed}, склеено строк=${cleanupResult.lineWrapsJoined}'
              '${(report?.softHyphenArtifactCount ?? 0) > 0 ? ', артефакты мягк. переноса=${report!.softHyphenArtifactCount}' : ''}',
              style: theme.textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 8),
          Container(
            constraints: const BoxConstraints(maxHeight: 150),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: theme.colorScheme.outlineVariant),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                previewText.isEmpty ? '(Пустой текстовый слой)' : previewText,
                style: theme.textTheme.bodySmall,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
