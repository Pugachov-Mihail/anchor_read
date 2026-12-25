import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/chapter.dart';
import '../../domain/services/anchor_read_engine.dart';
import '../state/providers.dart';
import '../theme/domain_labels.dart';
import 'self_check_reveal_screen.dart';

/// Focus screen for Blind Chapter Closure.
///
/// Crucially, neither [Chapter.body] nor any [Capture.text] is passed to or
/// rendered by this widget until the user saves their own reflection.
class BlindClosureScreen extends ConsumerStatefulWidget {
  const BlindClosureScreen({
    super.key,
    required this.chapterId,
    required this.chapterTitle,
    required this.preQuestion,
    this.preGuess,
    required this.confidenceBefore,
    required this.marginCues,
    required this.linkedAbstractionTitles,
    this.initialReflectionText = '',
    this.initialSurpriseLevel = SurpriseLevel.confirmed,
    this.initialOpenQuestion = '',
  });

  final String chapterId;
  final String chapterTitle;
  final String preQuestion;
  final String? preGuess;
  final int confidenceBefore;
  final List<String> marginCues;
  final List<String> linkedAbstractionTitles;
  final String initialReflectionText;
  final SurpriseLevel initialSurpriseLevel;
  final String initialOpenQuestion;

  @override
  ConsumerState<BlindClosureScreen> createState() => _BlindClosureScreenState();
}

class _BlindClosureScreenState extends ConsumerState<BlindClosureScreen> {
  late final TextEditingController _reflectionController;
  late final TextEditingController _openQuestionController;
  late SurpriseLevel _surpriseLevel;
  String? _errorText;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _reflectionController = TextEditingController(
      text: widget.initialReflectionText,
    );
    _openQuestionController = TextEditingController(
      text: widget.initialOpenQuestion,
    );
    _surpriseLevel = widget.initialSurpriseLevel;
  }

  @override
  void dispose() {
    _reflectionController.dispose();
    _openQuestionController.dispose();
    super.dispose();
  }

  Future<void> _saveReflection() async {
    setState(() {
      _saving = true;
      _errorText = null;
    });

    try {
      final outcome = await ref
          .read(vaultControllerProvider.notifier)
          .submitBlindClosure(
            chapterId: widget.chapterId,
            userText: _reflectionController.text,
            surpriseLevel: _surpriseLevel,
            openQuestion: _openQuestionController.text,
          );
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => SelfCheckRevealScreen(initialOutcome: outcome),
        ),
      );
    } on DomainValidationException catch (e) {
      setState(() {
        _errorText = e.message;
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text('Слепое закрытие: ${widget.chapterTitle}'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: theme.colorScheme.primary.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.visibility_off_outlined,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'Исходный текст главы и цитаты скрыты, чтобы вы сформулировали вывод из памяти. После сохранения откроется экран самопроверки.',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Контракт главы',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          widget.preQuestion,
                          style: theme.textTheme.bodyLarge,
                        ),
                        if (widget.preGuess != null &&
                            widget.preGuess!.trim().isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Исходная гипотеза (уверенность ${widget.confidenceBefore}/5): ${widget.preGuess}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                        if (widget.marginCues.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            'Ваши короткие крючки:',
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final cue in widget.marginCues)
                                Chip(label: Text(cue)),
                            ],
                          ),
                        ],
                        if (widget.linkedAbstractionTitles.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            'Привязанные абстракции: ${widget.linkedAbstractionTitles.join(', ')}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  key: const Key('blind_reflection_field'),
                  controller: _reflectionController,
                  maxLines: 7,
                  decoration: const InputDecoration(
                    labelText: 'Вывод своими словами *',
                    hintText:
                        'Ответьте на вопрос главы без опоры на цитаты. Что здесь главное и где границы идеи?',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Насколько ответ совпал с исходной гипотезой?',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                SegmentedButton<SurpriseLevel>(
                  segments: [
                    for (final level in SurpriseLevel.values)
                      ButtonSegment(
                        value: level,
                        label: Text(DomainLabels.surpriseLevel(level)),
                      ),
                  ],
                  selected: {_surpriseLevel},
                  onSelectionChanged: (set) =>
                      setState(() => _surpriseLevel = set.first),
                ),
                const SizedBox(height: 16),
                TextField(
                  key: const Key('blind_open_question_field'),
                  controller: _openQuestionController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Один открытый вопрос после главы',
                    hintText: 'Что осталось неясным или требует проверки дальше?',
                  ),
                ),
                if (_errorText != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _errorText!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
                const SizedBox(height: 20),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    key: const Key('blind_save_reflection_btn'),
                    onPressed: _saving ? null : _saveReflection,
                    icon: const Icon(Icons.check_circle_outline),
                    label: const Text('Сохранить вывод'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
