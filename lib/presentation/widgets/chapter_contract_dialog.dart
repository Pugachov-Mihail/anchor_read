import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/chapter.dart';
import '../../domain/services/anchor_read_engine.dart';
import '../state/providers.dart';

/// Dialog enforcing a pre-reading question contract before creating a chapter.
class ChapterContractDialog extends ConsumerStatefulWidget {
  const ChapterContractDialog({
    super.key,
    required this.sourceId,
    required this.sourceTitle,
    this.initialPreQuestion,
    this.hasPdf = false,
    this.pdfPageCount,
    this.initialContentMode,
  });

  final String sourceId;
  final String sourceTitle;
  final String? initialPreQuestion;
  final bool hasPdf;
  final int? pdfPageCount;
  final ChapterContentMode? initialContentMode;

  @override
  ConsumerState<ChapterContractDialog> createState() =>
      _ChapterContractDialogState();
}

class _ChapterContractDialogState extends ConsumerState<ChapterContractDialog> {
  final _titleController = TextEditingController();
  final _preQuestionController = TextEditingController();
  final _preGuessController = TextEditingController();
  final _bodyController = TextEditingController();
  final _pageStartController = TextEditingController(text: '1');
  final _pageEndController = TextEditingController(text: '1');

  late ChapterContentMode _contentMode;
  int _confidence = 3;
  String? _errorText;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _contentMode = widget.initialContentMode ??
        (widget.hasPdf
            ? ChapterContentMode.pdfRange
            : ChapterContentMode.markdown);
    final maxPages = widget.pdfPageCount ?? 1;
    _pageEndController.text = '$maxPages';
    final initial = widget.initialPreQuestion?.trim();
    if (initial != null && initial.isNotEmpty) {
      _preQuestionController.text = initial;
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _preQuestionController.dispose();
    _preGuessController.dispose();
    _bodyController.dispose();
    _pageStartController.dispose();
    _pageEndController.dispose();
    super.dispose();
  }

  Future<void> _importFile() async {
    final file = await ref.read(vaultControllerProvider.notifier).importTextFile();
    if (file == null) return;
    setState(() {
      _bodyController.text = file.content;
      if (_titleController.text.trim().isEmpty) {
        final dotIdx = file.name.lastIndexOf('.');
        _titleController.text =
            dotIdx > 0 ? file.name.substring(0, dotIdx) : file.name;
      }
    });
  }

  Future<void> _submit() async {
    final title = _titleController.text.trim();
    final question = _preQuestionController.text.trim();
    if (title.isEmpty) {
      setState(() => _errorText = 'Введите название главы.');
      return;
    }
    if (question.isEmpty) {
      setState(
        () => _errorText = 'Задайте вопрос контракта главы до начала чтения.',
      );
      return;
    }

    int? pageStart;
    int? pageEnd;
    if (_contentMode == ChapterContentMode.pdfRange) {
      pageStart = int.tryParse(_pageStartController.text.trim());
      pageEnd = int.tryParse(_pageEndController.text.trim());
      final maxPages = widget.pdfPageCount;
      if (pageStart == null ||
          pageEnd == null ||
          pageStart < 1 ||
          pageEnd < pageStart ||
          (maxPages != null && pageEnd > maxPages)) {
        setState(
          () => _errorText =
              'Укажите корректный диапазон страниц${maxPages != null ? ' (1–$maxPages)' : ''}.',
        );
        return;
      }
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });

    try {
      await ref.read(vaultControllerProvider.notifier).createChapter(
            sourceId: widget.sourceId,
            title: title,
            body: _contentMode == ChapterContentMode.markdown
                ? _bodyController.text
                : '',
            preQuestion: question,
            preGuess: _preGuessController.text,
            confidenceBefore: _confidence,
            contentMode: _contentMode,
            pageStart: pageStart,
            pageEnd: pageEnd,
          );
      if (mounted) {
        Navigator.of(context).pop(true);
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
    return AlertDialog(
      title: Text('Новая глава — ${widget.sourceTitle}'),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('chapter_title_field'),
                controller: _titleController,
                decoration: const InputDecoration(
                  labelText: 'Название главы *',
                  hintText: 'Например: Глава 4 — Изоляция транзакций',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('chapter_pre_question_field'),
                controller: _preQuestionController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Контракт: вопрос к главе до чтения *',
                  hintText:
                      'На какой главный вопрос вы хотите получить ответ из этой главы?',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('chapter_pre_guess_field'),
                controller: _preGuessController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Ваша исходная гипотеза (опционально)',
                  hintText: 'Что вы предполагаете до чтения?',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Flexible(
                    child: Text('Уверенность в гипотезе (1–5): '),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Slider(
                      value: _confidence.toDouble(),
                      min: 1,
                      max: 5,
                      divisions: 4,
                      label: '$_confidence',
                      onChanged: (v) => setState(() => _confidence = v.round()),
                    ),
                  ),
                  Text('$_confidence/5'),
                ],
              ),
              const SizedBox(height: 8),
              if (widget.hasPdf) ...[
                SegmentedButton<ChapterContentMode>(
                  segments: const [
                    ButtonSegment(
                      value: ChapterContentMode.pdfRange,
                      label: Text('Диапазон страниц PDF'),
                      icon: Icon(Icons.picture_as_pdf_outlined, size: 16),
                    ),
                    ButtonSegment(
                      value: ChapterContentMode.markdown,
                      label: Text('Текст Markdown'),
                      icon: Icon(Icons.article_outlined, size: 16),
                    ),
                  ],
                  selected: {_contentMode},
                  onSelectionChanged: (set) =>
                      setState(() => _contentMode = set.first),
                ),
                const SizedBox(height: 12),
              ],
              if (_contentMode == ChapterContentMode.pdfRange) ...[
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('chapter_pdf_start_field'),
                        controller: _pageStartController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Стр. с *',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        key: const Key('chapter_pdf_end_field'),
                        controller: _pageEndController,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: 'Стр. по *',
                          hintText: widget.pdfPageCount != null
                              ? 'до ${widget.pdfPageCount}'
                              : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ] else ...[
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    const Text('Текст главы (Markdown или чистый текст)'),
                    TextButton.icon(
                      onPressed: _importFile,
                      icon: const Icon(Icons.upload_file, size: 18),
                      label: const Text('Импорт .md / .txt'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TextField(
                  key: const Key('chapter_body_field'),
                  controller: _bodyController,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    hintText: 'Вставьте текст главы или загрузите файл...',
                  ),
                ),
              ],
              if (_errorText != null) ...[
                const SizedBox(height: 10),
                Text(
                  _errorText!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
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
          key: const Key('create_chapter_submit_btn'),
          onPressed: _saving ? null : _submit,
          child: const Text('Создать контракт и открыть'),
        ),
      ],
    );
  }
}
