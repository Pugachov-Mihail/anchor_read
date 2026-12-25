import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/abstraction.dart';
import '../../domain/entities/chapter.dart';
import '../../domain/entities/reflection.dart';
import '../../domain/entities/review_card.dart';
import '../../domain/heuristics/sm2_scheduler.dart';
import '../state/providers.dart';
import '../theme/domain_labels.dart';
import '../widgets/chapter_contract_dialog.dart';

/// Spaced repetition screen showing ONLY the question / abstraction challenge
/// first, then revealing the user's own reflection and SM-2 grading buttons.
class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen({super.key});

  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  final _recallAttemptController = TextEditingController();
  final _errorNoteController = TextEditingController();
  bool _isRevealed = false;
  bool _submitting = false;

  @override
  void dispose() {
    _recallAttemptController.dispose();
    _errorNoteController.dispose();
    super.dispose();
  }

  Future<void> _grade(ReviewCard card, ReviewQuality quality) async {
    setState(() => _submitting = true);
    await ref.read(vaultControllerProvider.notifier).submitReview(
          card: card,
          quality: quality,
          errorNote: _errorNoteController.text,
        );
    if (!mounted) return;
    _recallAttemptController.clear();
    _errorNoteController.clear();
    setState(() {
      _isRevealed = false;
      _submitting = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(vaultControllerProvider);
    final today = DateTime.now();
    final dueCards = state.dueReviewCardsOn(today);
    final chapterMap = {for (final c in state.chapters) c.id: c};
    final absMap = {for (final a in state.abstractions) a.id: a};
    final reflMap = {for (final r in state.reflections) r.chapterId: r};

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Интервальное повторение',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Chip(label: Text('На сегодня: ${dueCards.length}')),
                ],
              ),
              const SizedBox(height: 14),
              if (dueCards.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        const Icon(Icons.task_alt, size: 40),
                        const SizedBox(height: 10),
                        Text(
                          'Очередь повторения на сегодня пуста.',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Закройте новую главу или вернитесь завтра по расписанию SM-2.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                )
              else
                _buildActiveCard(
                  context: context,
                  card: dueCards.first,
                  chapterMap: chapterMap,
                  absMap: absMap,
                  reflMap: reflMap,
                ),
              const SizedBox(height: 20),
              if (state.openQuestions.isNotEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Открытые вопросы из прошлых глав (${state.openQuestions.length})',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        for (final item in state.openQuestions)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Wrap(
                              spacing: 10,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '• ${item.question} (${item.chapter.title})',
                                ),
                                OutlinedButton.icon(
                                  key: Key('review_open_q_${item.chapter.id}'),
                                  onPressed: () {
                                    showDialog<bool>(
                                      context: context,
                                      builder: (_) => ChapterContractDialog(
                                        sourceId: item.chapter.sourceId,
                                        sourceTitle: item.chapter.sourceTitle,
                                        initialPreQuestion: item.question,
                                      ),
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.note_add_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('В новую главу'),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActiveCard({
    required BuildContext context,
    required ReviewCard card,
    required Map<String, Chapter> chapterMap,
    required Map<String, Abstraction> absMap,
    required Map<String, Reflection> reflMap,
  }) {
    final theme = Theme.of(context);
    final isChapter = card.targetType == ReviewTargetType.chapter;
    final chapter = isChapter ? chapterMap[card.targetId] : null;
    final abstraction = !isChapter ? absMap[card.targetId] : null;
    final reflection = isChapter ? reflMap[card.targetId] : null;

    final promptTitle = isChapter
        ? 'Вопрос главы: ${chapter?.title ?? card.targetId}'
        : 'Запрос абстракции: ${abstraction?.title ?? card.targetId}';

    final promptQuestion = isChapter
        ? (chapter?.preQuestion ?? 'Вспомните главный вывод главы.')
        : 'Объясните «${abstraction?.title ?? ''}» без главного термина, приведите живой пример и границу применимости.';

    const scheduler = Sm2Scheduler();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              promptTitle,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Text(
              promptQuestion,
              style: theme.textTheme.titleMedium?.copyWith(fontSize: 18),
            ),
            if (card.lastErrorNote != null &&
                card.lastErrorNote!.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Прошлая заметка о пробеле: ${card.lastErrorNote}',
                style: TextStyle(color: theme.colorScheme.secondary),
              ),
            ],
            const SizedBox(height: 14),
            TextField(
              controller: _recallAttemptController,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Короткое припоминание своими словами',
                hintText: 'Сформулируйте ответ до того, как откроете вывод...',
              ),
            ),
            const SizedBox(height: 14),
            if (!_isRevealed)
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  key: const Key('review_reveal_btn'),
                  onPressed: () => setState(() => _isRevealed = true),
                  icon: const Icon(Icons.visibility_outlined),
                  label: const Text('Показать мой вывод'),
                ),
              )
            else ...[
              const Divider(height: 24),
              Text(
                'Ваш сохранённый вывод:',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              if (isChapter) ...[
                Text(
                  reflection?.userText.isNotEmpty == true
                      ? reflection!.userText
                      : 'Вывод для этой главы пока не сохранён.',
                ),
                if (reflection != null &&
                    reflection.exampleNote.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Пример: ${reflection.exampleNote}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
                if (reflection != null &&
                    reflection.boundaryNote.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Граница: ${reflection.boundaryNote}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ] else ...[
                Text(
                  abstraction?.plainSummary.isNotEmpty == true
                      ? abstraction!.plainSummary
                      : 'Описание пока не заполнено.',
                ),
                if (abstraction != null &&
                    abstraction.boundaries.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Границы: ${abstraction.boundaries}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
              const SizedBox(height: 14),
              TextField(
                controller: _errorNoteController,
                decoration: const InputDecoration(
                  labelText: 'Заметка о неточности (опционально)',
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final quality in ReviewQuality.values)
                    Builder(
                      builder: (ctx) {
                        final preview = scheduler.schedule(
                          card: card,
                          quality: quality,
                          now: DateTime.now(),
                        );
                        return OutlinedButton(
                          key: Key('review_grade_${quality.name}'),
                          onPressed: _submitting
                              ? null
                              : () => _grade(card, quality),
                          child: Text(
                            '${DomainLabels.reviewQuality(quality)} (${preview.intervalDays} дн.)',
                          ),
                        );
                      },
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
