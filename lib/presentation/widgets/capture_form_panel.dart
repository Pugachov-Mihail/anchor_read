import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/abstraction.dart';
import '../../domain/entities/capture.dart';
import '../../domain/entities/entity_link.dart';
import '../../domain/pdf/pdf_text_cleanup.dart';
import '../../domain/services/anchor_read_engine.dart';
import '../state/providers.dart';
import '../theme/domain_labels.dart';
import 'wip_warning_dialog.dart';

/// Shared quick-capture form supporting quotes, definitions, short margin cues,
/// optional direct abstraction linking, and soft WIP limit warnings.
class CaptureFormPanel extends ConsumerStatefulWidget {
  const CaptureFormPanel({
    super.key,
    required this.chapterId,
    required this.abstractions,
    this.textController,
    this.capturedPageNumber,
    this.capturedPrintedPage,
    this.requestedKind,
    this.requestedKindSignal = 0,
    this.enabled = true,
    this.showPdfCleanupControls = false,
    this.onResetPage,
    this.onNavigateToInbox,
    this.onSaved,
  });

  final String chapterId;
  final List<Abstraction> abstractions;
  final TextEditingController? textController;
  final int? capturedPageNumber;
  final int? capturedPrintedPage;
  final CaptureKind? requestedKind;
  final int requestedKindSignal;
  final bool enabled;
  final bool showPdfCleanupControls;
  final VoidCallback? onResetPage;
  final VoidCallback? onNavigateToInbox;
  final VoidCallback? onSaved;

  @override
  ConsumerState<CaptureFormPanel> createState() => _CaptureFormPanelState();
}

class _CaptureFormPanelState extends ConsumerState<CaptureFormPanel> {
  late final TextEditingController _textController;
  late final bool _ownsTextController;
  final _cueController = TextEditingController();
  final _antiAnalogyController = TextEditingController();

  CaptureKind _kind = CaptureKind.quote;
  String? _selectedAbstractionId;
  LinkRelation _relation = LinkRelation.supports;
  bool _mergeHyphenations = true;
  String? _errorText;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _ownsTextController = widget.textController == null;
    _textController = widget.textController ?? TextEditingController();
    if (widget.requestedKind != null) {
      _kind = widget.requestedKind!;
    }
  }

  @override
  void didUpdateWidget(covariant CaptureFormPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.requestedKind != null &&
        widget.requestedKindSignal != oldWidget.requestedKindSignal) {
      setState(() => _kind = widget.requestedKind!);
    }
  }

  @override
  void dispose() {
    if (_ownsTextController) {
      _textController.dispose();
    }
    _cueController.dispose();
    _antiAnalogyController.dispose();
    super.dispose();
  }

  void _applyCleanupToCurrentText() {
    final raw = _textController.text;
    if (raw.trim().isEmpty) return;
    final res = const PdfTextCleanup().clean(
      raw,
      mergeHyphenations: _mergeHyphenations,
    );
    setState(() {
      _textController.text = res.cleanedText;
      _errorText = null;
    });
  }

  Future<void> _submit({bool bypassWipLimit = false}) async {
    if (!widget.enabled || _saving) {
      return;
    }
    final text = _textController.text.trim();
    final cue = _cueController.text.trim();
    if (text.isEmpty) {
      setState(() => _errorText = 'Выделите или вставьте фрагмент текста.');
      return;
    }
    if (cue.isEmpty) {
      setState(
        () => _errorText = 'Укажите короткий крючок на полях («зачем сохранил»).',
      );
      return;
    }
    if (_selectedAbstractionId != null &&
        _relation == LinkRelation.analogy &&
        _antiAnalogyController.text.trim().isEmpty) {
      setState(
        () => _errorText =
            'Для связи типа «Аналогия» укажите, где эта аналогия врёт.',
      );
      return;
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });

    try {
      final controller = ref.read(vaultControllerProvider.notifier);
      final outcome = await controller.addCapture(
        chapterId: widget.chapterId,
        kind: _kind,
        text: text,
        marginCue: cue,
        abstractionId: _selectedAbstractionId,
        relation: _relation,
        antiAnalogy: _relation == LinkRelation.analogy
            ? _antiAnalogyController.text.trim()
            : null,
        pageNumber: widget.capturedPageNumber,
        printedPage: widget.capturedPrintedPage,
        bypassWipLimit: bypassWipLimit,
      );

      if (outcome.wipLimitTriggered && outcome.wipStatus != null && mounted) {
        setState(() => _saving = false);
        final action = await showDialog<WipDialogAction>(
          context: context,
          builder: (ctx) => WipWarningDialog(
            wipStatus: outcome.wipStatus!,
            onDropCapture: controller.dropCapture,
          ),
        );
        if (action == WipDialogAction.bypassAndSave) {
          await _submit(bypassWipLimit: true);
        } else if (action == WipDialogAction.goToInbox) {
          widget.onNavigateToInbox?.call();
        }
        return;
      }

      _textController.clear();
      _cueController.clear();
      _antiAnalogyController.clear();
      widget.onResetPage?.call();
      setState(() => _saving = false);
      widget.onSaved?.call();
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('Зацепка сохранена.')),
          );
      }
    } on DomainValidationException catch (e) {
      setState(() {
        _errorText = e.message;
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final validAbsId = widget.abstractions.any((a) => a.id == _selectedAbstractionId)
        ? _selectedAbstractionId
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<CaptureKind>(
          segments: const [
            ButtonSegment(
              value: CaptureKind.quote,
              label: Text('Цитата'),
              icon: Icon(Icons.format_quote, size: 16),
            ),
            ButtonSegment(
              value: CaptureKind.definition,
              label: Text('Определение'),
              icon: Icon(Icons.menu_book_outlined, size: 16),
            ),
          ],
          selected: {_kind},
          onSelectionChanged: widget.enabled
              ? (set) => setState(() => _kind = set.first)
              : null,
        ),
        if (!widget.enabled) ...[
          const SizedBox(height: 8),
          Text(
            'Сначала задайте вопрос контракта главы, чтобы разблокировать захват.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.secondary,
              fontSize: 12,
            ),
          ),
        ],
        if (widget.capturedPageNumber != null ||
            widget.showPdfCleanupControls) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (widget.capturedPageNumber != null)
                InputChip(
                  label: Text(
                    'PDF стр. ${widget.capturedPageNumber}'
                    '${widget.capturedPrintedPage != null ? ' (кн. ${widget.capturedPrintedPage})' : ''}',
                  ),
                  onDeleted: widget.onResetPage,
                ),
              if (widget.showPdfCleanupControls) ...[
                FilterChip(
                  label: const Text('Склеивать переносы'),
                  selected: _mergeHyphenations,
                  onSelected: widget.enabled
                      ? (v) => setState(() => _mergeHyphenations = v)
                      : null,
                ),
                ActionChip(
                  key: const Key('clean_capture_text_btn'),
                  avatar: const Icon(Icons.cleaning_services_outlined, size: 15),
                  label: const Text('Очистить текст'),
                  onPressed: widget.enabled ? _applyCleanupToCurrentText : null,
                ),
              ],
            ],
          ),
        ],
        const SizedBox(height: 10),
        TextField(
          key: const Key('capture_text_field'),
          controller: _textController,
          enabled: widget.enabled,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Фрагмент текста *',
            hintText: 'Выделите в главе или вставьте вручную...',
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('capture_cue_field'),
          controller: _cueController,
          enabled: widget.enabled,
          maxLength: maxMarginCueLength,
          decoration: const InputDecoration(
            labelText: 'Крючок на полях («зачем сохранил») *',
            hintText: 'Короткая подсказка своими словами',
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String?>(
          initialValue: validAbsId,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Куда сохранить',
          ),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('В Инбокс (разобрать позже)'),
            ),
            for (final abs in widget.abstractions)
              DropdownMenuItem<String?>(
                value: abs.id,
                child: Text(
                  'Абстракция: ${abs.title}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: widget.enabled
              ? (val) => setState(() => _selectedAbstractionId = val)
              : null,
        ),
        if (validAbsId != null) ...[
          const SizedBox(height: 10),
          DropdownButtonFormField<LinkRelation>(
            initialValue: _relation,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Тип связи'),
            items: [
              for (final rel in LinkRelation.values)
                DropdownMenuItem(
                  value: rel,
                  child: Text(DomainLabels.relation(rel)),
                ),
            ],
            onChanged: widget.enabled
                ? (val) {
                    if (val != null) setState(() => _relation = val);
                  }
                : null,
          ),
          if (_relation == LinkRelation.analogy) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _antiAnalogyController,
              enabled: widget.enabled,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Где эта аналогия врёт *',
              ),
            ),
          ],
        ],
        if (_errorText != null) ...[
          const SizedBox(height: 8),
          Text(
            _errorText!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 10),
        FilledButton.icon(
          key: const Key('capture_save_btn'),
          onPressed: (!widget.enabled || _saving) ? null : () => _submit(),
          icon: const Icon(Icons.bookmark_add_outlined, size: 18),
          label: const Text('Сохранить зацепку'),
        ),
      ],
    );
  }
}
