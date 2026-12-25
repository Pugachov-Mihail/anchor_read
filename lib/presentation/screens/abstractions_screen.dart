import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/abstraction.dart';
import '../../domain/entities/entity_link.dart';
import '../../domain/heuristics/maturity_evaluator.dart';
import '../../domain/services/anchor_read_engine.dart';
import '../state/providers.dart';
import '../state/vault_state.dart';
import '../theme/domain_labels.dart';
import '../widgets/link_abstraction_dialog.dart';
import 'inbox_screen.dart';

/// Abstractions catalog with maturity filters (`seed`/`draft`/`solid`),
/// RU/EN morphological FTS5 search, detail view, and typed links.
class AbstractionsScreen extends ConsumerStatefulWidget {
  const AbstractionsScreen({
    super.key,
    required this.isDesktop,
    required this.onOpenChapter,
  });

  final bool isDesktop;
  final void Function(String chapterId) onOpenChapter;

  @override
  ConsumerState<AbstractionsScreen> createState() => _AbstractionsScreenState();
}

class _AbstractionsScreenState extends ConsumerState<AbstractionsScreen> {
  final _searchController = TextEditingController();
  AbstractionMaturity? _filter;
  List<Abstraction>? _searchResults;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _runSearch(String query) async {
    if (query.trim().isEmpty) {
      setState(() => _searchResults = null);
      return;
    }
    final results = await ref
        .read(vaultControllerProvider.notifier)
        .searchAbstractions(query, maturity: _filter);
    if (mounted) {
      setState(() => _searchResults = results);
    }
  }

  Future<void> _openEditDialog(Abstraction abstraction) async {
    final titleCtrl = TextEditingController(text: abstraction.title);
    final summaryCtrl = TextEditingController(text: abstraction.plainSummary);
    final boundariesCtrl = TextEditingController(text: abstraction.boundaries);
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Редактировать абстракцию'),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(labelText: 'Название *'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: summaryCtrl,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Суть своими словами без жаргона',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: boundariesCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Границы применимости («где не работает»)',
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
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  await ref
                      .read(vaultControllerProvider.notifier)
                      .updateAbstraction(
                        abstractionId: abstraction.id,
                        title: titleCtrl.text,
                        plainSummary: summaryCtrl.text,
                        boundaries: boundariesCtrl.text,
                      );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                } on DomainValidationException catch (e) {
                  setDialogState(() => error = e.message);
                }
              },
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );

    titleCtrl.dispose();
    summaryCtrl.dispose();
    boundariesCtrl.dispose();
  }

  Future<void> _addAbstractionLink(
    Abstraction fromAbs,
    List<Abstraction> allAbstractions,
  ) async {
    final targets = allAbstractions
        .where((a) => a.id != fromAbs.id)
        .toList(growable: false);
    if (targets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Нужна хотя бы ещё одна абстракция для связи.'),
        ),
      );
      return;
    }

    final result = await showDialog<LinkDialogResult>(
      context: context,
      builder: (_) => LinkAbstractionDialog(
        abstractions: targets,
        title: 'Связать «${fromAbs.title}» с другой абстракцией',
      ),
    );
    if (result == null) return;

    try {
      await ref.read(vaultControllerProvider.notifier).addEntityLink(
            fromType: LinkEndpointType.abstraction,
            fromId: fromAbs.id,
            toType: LinkEndpointType.abstraction,
            toId: result.abstractionId,
            relation: result.relation,
            whyNote: result.whyNote,
            antiAnalogy: result.antiAnalogy,
          );
    } on DomainValidationException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    }
  }

  void _openMobileInboxAssembler() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Сборка из Инбокса')),
          body: const InboxScreen(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(vaultControllerProvider);
    final items = (_searchResults ?? state.abstractions)
        .where((a) => _filter == null || a.maturity == _filter)
        .toList(growable: false);
    final selected = items.any((a) => a.id == state.selectedAbstraction?.id)
        ? state.selectedAbstraction
        : (items.isEmpty ? null : items.first);

    final listPane = Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Абстракции (${items.length})',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  if (!widget.isDesktop)
                    OutlinedButton.icon(
                      onPressed: _openMobileInboxAssembler,
                      icon: const Icon(Icons.inbox_outlined, size: 18),
                      label: Text('Из инбокса (${state.inboxCaptures.length})'),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _searchController,
                onChanged: _runSearch,
                decoration: InputDecoration(
                  hintText: 'Поиск по формам слов (напр. «транзакции»)...',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _searchController.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _searchController.clear();
                            _runSearch('');
                          },
                        ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('Все'),
                    selected: _filter == null,
                    onSelected: (_) => setState(() => _filter = null),
                  ),
                  for (final m in AbstractionMaturity.values)
                    ChoiceChip(
                      label: Text(DomainLabels.maturity(m)),
                      selected: _filter == m,
                      onSelected: (_) => setState(() => _filter = m),
                    ),
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Абстракции не найдены. Соберите новую модель из 2–3 зацепок в Инбоксе.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (ctx, index) {
                    final abs = items[index];
                    final isCurrent = selected?.id == abs.id;
                    return Card(
                      color: isCurrent
                          ? Theme.of(ctx)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.08)
                          : null,
                      child: ListTile(
                        title: Text(abs.title),
                        subtitle: Text(
                          abs.plainSummary.isEmpty
                              ? 'Нет описания своими словами'
                              : abs.plainSummary,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Chip(
                          label: Text(DomainLabels.maturity(abs.maturity)),
                        ),
                        onTap: () {
                          ref
                              .read(vaultControllerProvider.notifier)
                              .selectAbstraction(abs.id);
                          if (!widget.isDesktop) {
                            Navigator.of(ctx).push(
                              MaterialPageRoute<void>(
                                builder: (_) => Scaffold(
                                  appBar: AppBar(title: Text(abs.title)),
                                  body: SingleChildScrollView(
                                    padding: const EdgeInsets.all(16),
                                    child: _buildDetail(ctx, state, abs),
                                  ),
                                ),
                              ),
                            );
                          }
                        },
                      ),
                    );
                  },
                ),
        ),
      ],
    );

    if (!widget.isDesktop) {
      return listPane;
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: 390, child: listPane),
        const VerticalDivider(width: 1),
        Expanded(
          child: selected == null
              ? Center(
                  child: Text(
                    'Выберите абстракцию для просмотра деталей и связей.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: _buildDetail(context, state, selected),
                ),
        ),
      ],
    );
  }

  Widget _buildDetail(
    BuildContext context,
    VaultUiState state,
    Abstraction abs,
  ) {
    final theme = Theme.of(context);
    final assessment = const MaturityEvaluator().evaluate(
      abstraction: abs,
      allLinks: state.links,
      allChapters: state.chapters,
      allCaptures: state.captures,
      allReflections: state.reflections,
    );

    final touchingLinks = state.links
        .where(
          (l) =>
              (l.fromType == LinkEndpointType.abstraction &&
                  l.fromId == abs.id) ||
              (l.toType == LinkEndpointType.abstraction && l.toId == abs.id),
        )
        .toList(growable: false);

    final linkedCaptures = state.captures
        .where((c) => c.abstractionId == abs.id)
        .toList(growable: false);

    final chapterMap = {for (final ch in state.chapters) ch.id: ch};
    final absMap = {for (final a in state.abstractions) a.id: a};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(abs.title, style: theme.textTheme.headlineSmall),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Chip(label: Text(DomainLabels.maturity(abs.maturity))),
                OutlinedButton.icon(
                  onPressed: () => _openEditDialog(abs),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Редактировать'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Суть своими словами', style: theme.textTheme.titleMedium),
                const SizedBox(height: 6),
                Text(
                  abs.plainSummary.isEmpty
                      ? 'Пока не заполнено.'
                      : abs.plainSummary,
                ),
                const SizedBox(height: 14),
                Text(
                  'Границы применимости («где не работает»)',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  abs.boundaries.isEmpty ? 'Пока не указаны.' : abs.boundaries,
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
                Text('Критерии зрелости (до «solid»)', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Chip(
                      avatar: Icon(
                        assessment.distinctSourceCount >= 2
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        size: 18,
                      ),
                      label: Text('Источников: ${assessment.distinctSourceCount}/2'),
                    ),
                    Chip(
                      avatar: Icon(
                        assessment.hasExample
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        size: 18,
                      ),
                      label: const Text('Есть пример'),
                    ),
                    Chip(
                      avatar: Icon(
                        assessment.hasBoundaries
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        size: 18,
                      ),
                      label: const Text('Указаны границы'),
                    ),
                    Chip(
                      avatar: Icon(
                        !assessment.hasJargonBias
                            ? Icons.check_circle
                            : Icons.warning_amber,
                        size: 18,
                      ),
                      label: Text(
                        assessment.hasJargonBias
                            ? 'Жаргонный перекос'
                            : 'Без жаргонного перекоса',
                      ),
                    ),
                  ],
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
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Связи (${touchingLinks.length + linkedCaptures.length})',
                      style: theme.textTheme.titleMedium,
                    ),
                    OutlinedButton.icon(
                      key: const Key('add_abstraction_link_btn'),
                      onPressed: () =>
                          _addAbstractionLink(abs, state.abstractions),
                      icon: const Icon(Icons.add_link, size: 18),
                      label: const Text('Добавить связь'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (final link in touchingLinks) ...[
                  Builder(
                    builder: (ctx) {
                      final isOutgoing =
                          link.fromType == LinkEndpointType.abstraction &&
                              link.fromId == abs.id;
                      final peerType = isOutgoing ? link.toType : link.fromType;
                      final peerId = isOutgoing ? link.toId : link.fromId;
                      final peerLabel = switch (peerType) {
                        LinkEndpointType.chapter =>
                          'Глава: ${chapterMap[peerId]?.title ?? peerId}',
                        LinkEndpointType.abstraction =>
                          'Абстракция: ${absMap[peerId]?.title ?? peerId}',
                        LinkEndpointType.capture => 'Зацепка: $peerId',
                        LinkEndpointType.source => 'Источник: $peerId',
                      };
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${DomainLabels.relation(link.relation)} → $peerLabel',
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (link.whyNote != null &&
                                link.whyNote!.isNotEmpty)
                              Text('Почему: ${link.whyNote}'),
                            if (link.antiAnalogy != null &&
                                link.antiAnalogy!.isNotEmpty)
                              Text(
                                'Где аналогия врёт: ${link.antiAnalogy}',
                                style: TextStyle(
                                  color: theme.colorScheme.secondary,
                                ),
                              ),
                          ],
                        ),
                        trailing: peerType == LinkEndpointType.chapter ||
                                peerType == LinkEndpointType.abstraction
                            ? IconButton(
                                icon: const Icon(Icons.arrow_forward),
                                onPressed: () {
                                  if (peerType == LinkEndpointType.chapter) {
                                    widget.onOpenChapter(peerId);
                                  } else {
                                    ref
                                        .read(vaultControllerProvider.notifier)
                                        .selectAbstraction(peerId);
                                  }
                                },
                              )
                            : null,
                      );
                    },
                  ),
                ],
                for (final cap in linkedCaptures)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${DomainLabels.captureKind(cap.kind)}: ${cap.marginCue}',
                    ),
                    subtitle: Text(cap.text),
                    trailing: IconButton(
                      icon: const Icon(Icons.menu_book_outlined),
                      onPressed: () => widget.onOpenChapter(cap.chapterId),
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
