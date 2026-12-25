import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/capture.dart';
import '../../domain/entities/entity_link.dart';
import '../../domain/heuristics/copy_paste_detector.dart';
import '../../domain/heuristics/jargon_check.dart';
import '../../domain/heuristics/related_abstractions_ranker.dart';
import '../../domain/services/anchor_read_engine.dart';
import '../state/providers.dart';
import '../state/vault_state.dart';
import '../theme/domain_labels.dart';
import '../widgets/chapter_contract_dialog.dart';
import '../widgets/highlight_overlap_text.dart';
import '../widgets/link_abstraction_dialog.dart';

/// Post-closure verification screen revealing saved captures, CopyPasteDetector
/// highlights, JargonCheck hints, a 4-item checklist, and related abstractions.
class SelfCheckRevealScreen extends ConsumerStatefulWidget {
  const SelfCheckRevealScreen({
    super.key,
    required this.initialOutcome,
  });

  final BlindClosureOutcome initialOutcome;

  @override
  ConsumerState<SelfCheckRevealScreen> createState() =>
      _SelfCheckRevealScreenState();
}

class _SelfCheckRevealScreenState extends ConsumerState<SelfCheckRevealScreen> {
  late CopyPasteResult _copyPaste;
  late JargonCheckResult _jargon;
  late List<RelatedAbstractionSuggestion> _suggestions;

  late bool _hasOwnExample;
  late bool _preservedConstraints;
  late bool _explainableWithoutJargon;
  late final TextEditingController _exampleNoteController;
  late final TextEditingController _boundaryNoteController;
  late final TextEditingController _openQuestionController;

  bool _savingChecklist = false;

  @override
  void initState() {
    super.initState();
    _copyPaste = widget.initialOutcome.copyPasteResult;
    _jargon = widget.initialOutcome.jargonResult;
    _suggestions = widget.initialOutcome.suggestions;

    final refl = widget.initialOutcome.reflection;
    _hasOwnExample = refl.hasOwnExample;
    _preservedConstraints = refl.preservedConstraints;
    _explainableWithoutJargon = refl.explainableWithoutJargon;
    _exampleNoteController = TextEditingController(text: refl.exampleNote);
    _boundaryNoteController = TextEditingController(text: refl.boundaryNote);
    _openQuestionController = TextEditingController(text: refl.openQuestion);
  }

  @override
  void dispose() {
    _exampleNoteController.dispose();
    _boundaryNoteController.dispose();
    _openQuestionController.dispose();
    super.dispose();
  }

  Future<void> _saveChecklist() async {
    setState(() => _savingChecklist = true);
    final res = await ref.read(vaultControllerProvider.notifier).updateSelfCheck(
          chapterId: widget.initialOutcome.chapter.id,
          hasOwnExample: _hasOwnExample,
          exampleNote: _exampleNoteController.text,
          preservedConstraints: _preservedConstraints,
          boundaryNote: _boundaryNoteController.text,
          explainableWithoutJargon: _explainableWithoutJargon,
          openQuestion: _openQuestionController.text,
        );
    setState(() {
      _copyPaste = res.copyPaste;
      _jargon = res.jargon;
      _savingChecklist = false;
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Самопроверка сохранена.')),
      );
    }
  }

  Future<void> _openNextChapterFromQuestion() async {
    final question = _openQuestionController.text.trim();
    if (question.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Сначала сформулируйте открытый вопрос в пункте 4.'),
        ),
      );
      return;
    }
    final ch = widget.initialOutcome.chapter;
    final created = await showDialog<bool>(
      context: context,
      builder: (_) => ChapterContractDialog(
        sourceId: ch.sourceId,
        sourceTitle: ch.sourceTitle,
        initialPreQuestion: question,
      ),
    );
    if (created == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Создана новая глава с вопросом из самопроверки.'),
        ),
      );
    }
  }

  Future<void> _linkSuggestedAbstraction(String abstractionId) async {
    final state = ref.read(vaultControllerProvider);
    final result = await showDialog<LinkDialogResult>(
      context: context,
      builder: (_) => LinkAbstractionDialog(
        abstractions: state.abstractions,
        initialAbstractionId: abstractionId,
        title: 'Связать главу с абстракцией',
      ),
    );
    if (result == null) return;

    try {
      final controller = ref.read(vaultControllerProvider.notifier);
      await controller.addEntityLink(
        fromType: LinkEndpointType.chapter,
        fromId: widget.initialOutcome.chapter.id,
        toType: LinkEndpointType.abstraction,
        toId: result.abstractionId,
        relation: result.relation,
        whyNote: result.whyNote,
        antiAnalogy: result.antiAnalogy,
      );
      final updatedSuggestions = await controller.suggestRelatedAbstractions(
        widget.initialOutcome.chapter.id,
      );
      if (mounted) {
        setState(() => _suggestions = updatedSuggestions);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Связь добавлена.')),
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

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(vaultControllerProvider);
    final chapterId = widget.initialOutcome.chapter.id;
    final chapterCaptures = state.captures
        .where((c) => c.chapterId == chapterId)
        .toList(growable: false);
    final isWide = MediaQuery.sizeOf(context).width >= 900;

    final leftPane = _buildReflectionColumn(context);
    final rightPane = _buildVerifyColumn(context, chapterCaptures);

    return Scaffold(
      appBar: AppBar(
        title: Text('Самопроверка: ${widget.initialOutcome.chapter.title}'),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.done),
            label: const Text('К читалке'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: isWide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: leftPane,
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  flex: 6,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: rightPane,
                  ),
                ),
              ],
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  leftPane,
                  const SizedBox(height: 16),
                  rightPane,
                ],
              ),
            ),
    );
  }

  Widget _buildReflectionColumn(BuildContext context) {
    final theme = Theme.of(context);
    final percent = (_copyPaste.overlapRatio * 100).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Ваш вывод', style: theme.textTheme.titleMedium),
                    Chip(
                      label: Text('Пересечение с цитатами: $percent%'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                HighlightOverlapText(
                  text: widget.initialOutcome.reflection.userText,
                  spans: _copyPaste.matchedSpans,
                ),
              ],
            ),
          ),
        ),
        if (_copyPaste.isOverThreshold) ...[
          const SizedBox(height: 12),
          _NoticeBanner(
            icon: Icons.content_copy_outlined,
            color: theme.colorScheme.secondary,
            text: _copyPaste.warningMessage!,
          ),
        ],
        if (_jargon.hasJargonBias && _jargon.hintMessage != null) ...[
          const SizedBox(height: 12),
          _NoticeBanner(
            icon: Icons.lightbulb_outline,
            color: theme.colorScheme.primary,
            text: _jargon.hintMessage!,
          ),
        ],
      ],
    );
  }

  Widget _buildVerifyColumn(
    BuildContext context,
    List<Capture> chapterCaptures,
  ) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Раскрытые зацепки (${chapterCaptures.length})',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                if (chapterCaptures.isEmpty)
                  Text(
                    'В этой главе не было сохранённых цитат или определений.',
                    style: theme.textTheme.bodySmall,
                  )
                else
                  for (final cap in chapterCaptures)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${DomainLabels.captureKind(cap.kind)} • ${cap.marginCue}',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                              if (cap.pageNumber != null)
                                ActionChip(
                                  key: Key('jump_to_pdf_page_${cap.id}'),
                                  avatar: const Icon(
                                    Icons.picture_as_pdf_outlined,
                                    size: 14,
                                  ),
                                  label: Text(
                                    'стр. ${cap.printedPage ?? cap.pageNumber}',
                                  ),
                                  tooltip: 'Открыть PDF стр. ${cap.pageNumber}',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () {
                                    ref
                                        .read(vaultControllerProvider.notifier)
                                        .requestJumpToPdfPage(
                                          chapterId: cap.chapterId,
                                          pageNumber: cap.pageNumber!,
                                        );
                                    Navigator.of(context).pop();
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          SelectableText(cap.text),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Чек-лист самопроверки (4 пункта)',
                  style: theme.textTheme.titleMedium,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('1. Приведён собственный живой пример'),
                  value: _hasOwnExample,
                  onChanged: (v) => setState(() => _hasOwnExample = v),
                ),
                TextField(
                  controller: _exampleNoteController,
                  decoration: const InputDecoration(
                    labelText: 'Ваш пример',
                    hintText: 'Опишите конкретный жизненный или рабочий случай',
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('2. Сохранены ограничения и границы'),
                  value: _preservedConstraints,
                  onChanged: (v) => setState(() => _preservedConstraints = v),
                ),
                TextField(
                  controller: _boundaryNoteController,
                  decoration: const InputDecoration(
                    labelText: 'Где правило НЕ работает',
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('3. Объяснимо без главного термина'),
                  value: _explainableWithoutJargon,
                  onChanged: (v) =>
                      setState(() => _explainableWithoutJargon = v),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _openQuestionController,
                  decoration: const InputDecoration(
                    labelText: '4. Открытый вопрос для следующей итерации',
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    key: const Key('create_chapter_from_open_question_btn'),
                    onPressed: _openNextChapterFromQuestion,
                    icon: const Icon(Icons.note_add_outlined, size: 18),
                    label: const Text('Создать главу по этому вопросу'),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  key: const Key('self_check_save_btn'),
                  onPressed: _savingChecklist ? null : _saveChecklist,
                  child: const Text('Сохранить самопроверку'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Похожие абстракции для быстрой привязки',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (_suggestions.isEmpty)
                  Text(
                    'Новых непривязанных совпадений не найдено.',
                    style: theme.textTheme.bodySmall,
                  )
                else
                  for (final item in _suggestions)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(item.abstraction.title),
                      subtitle: Text(item.reason),
                      trailing: OutlinedButton(
                        onPressed: () =>
                            _linkSuggestedAbstraction(item.abstraction.id),
                        child: const Text('Привязать'),
                      ),
                    ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
