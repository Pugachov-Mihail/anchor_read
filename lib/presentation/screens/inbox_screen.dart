import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/capture.dart';
import '../../domain/entities/entity_link.dart';
import '../../domain/services/anchor_read_engine.dart';
import '../state/providers.dart';
import '../theme/domain_labels.dart';
import '../widgets/link_abstraction_dialog.dart';

/// Triage screen for inbox captures with WIP badge and 2–3 capture assembly.
class InboxScreen extends ConsumerStatefulWidget {
  const InboxScreen({super.key});

  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen> {
  final Set<String> _selectedIds = <String>{};

  Future<void> _assembleAbstraction(List<Capture> selectedCaptures) async {
    final titleCtrl = TextEditingController();
    final summaryCtrl = TextEditingController();
    final boundariesCtrl = TextEditingController();
    final relations = <String, LinkRelation>{
      for (final c in selectedCaptures) c.id: LinkRelation.supports,
    };
    final antiCtrls = <String, TextEditingController>{
      for (final c in selectedCaptures) c.id: TextEditingController(),
    };
    String? errorText;

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Собрать абстракцию (${selectedCaptures.length} зацепки)'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const Key('assemble_title_field'),
                    controller: titleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Название абстракции *',
                      hintText: 'Короткое имя концепта (будет [[Вики-ссылкой]])',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('assemble_summary_field'),
                    controller: summaryCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Суть своими словами без жаргона',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('assemble_boundaries_field'),
                    controller: boundariesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Границы применимости («где не работает»)',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Типы связей для выбранных зацепок:',
                    style: Theme.of(ctx).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  for (final cap in selectedCaptures)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                cap.marginCue,
                                style: Theme.of(ctx).textTheme.titleSmall,
                              ),
                              const SizedBox(height: 6),
                              DropdownButtonFormField<LinkRelation>(
                                initialValue: relations[cap.id],
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Тип связи',
                                  isDense: true,
                                ),
                                items: [
                                  for (final rel in LinkRelation.values)
                                    DropdownMenuItem(
                                      value: rel,
                                      child: Text(DomainLabels.relation(rel)),
                                    ),
                                ],
                                onChanged: (val) {
                                  if (val != null) {
                                    setDialogState(() {
                                      relations[cap.id] = val;
                                      errorText = null;
                                    });
                                  }
                                },
                              ),
                              if (relations[cap.id] == LinkRelation.analogy) ...[
                                const SizedBox(height: 8),
                                TextField(
                                  controller: antiCtrls[cap.id],
                                  decoration: const InputDecoration(
                                    labelText: 'Где эта аналогия врёт *',
                                    isDense: true,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (errorText != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorText!,
                      style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              key: const Key('assemble_submit_btn'),
              onPressed: () async {
                try {
                  await ref
                      .read(vaultControllerProvider.notifier)
                      .assembleAbstractionFromCaptures(
                        title: titleCtrl.text,
                        plainSummary: summaryCtrl.text,
                        boundaries: boundariesCtrl.text,
                        captureIds:
                            selectedCaptures.map((c) => c.id).toList(),
                        relationsByCaptureId: relations,
                        antiAnalogiesByCaptureId: {
                          for (final entry in antiCtrls.entries)
                            entry.key: entry.value.text,
                        },
                      );
                  if (ctx.mounted) Navigator.of(ctx).pop(true);
                } on DomainValidationException catch (e) {
                  setDialogState(() => errorText = e.message);
                }
              },
              child: const Text('Создать абстракцию'),
            ),
          ],
        ),
      ),
    );

    titleCtrl.dispose();
    summaryCtrl.dispose();
    boundariesCtrl.dispose();
    for (final ctrl in antiCtrls.values) {
      ctrl.dispose();
    }

    if (created == true && mounted) {
      setState(() => _selectedIds.clear());
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Абстракция собрана из зацепок Инбокса.')),
      );
    }
  }

  Future<void> _linkSingleCapture(Capture capture) async {
    final abstractions = ref.read(vaultControllerProvider).abstractions;
    if (abstractions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Сначала соберите хотя бы одну абстракцию из зацепок.'),
        ),
      );
      return;
    }

    final result = await showDialog<LinkDialogResult>(
      context: context,
      builder: (_) => LinkAbstractionDialog(
        abstractions: abstractions,
        title: 'Привязать зацепку: ${capture.marginCue}',
      ),
    );
    if (result == null) return;

    try {
      await ref.read(vaultControllerProvider.notifier).linkCaptureToAbstraction(
            captureId: capture.id,
            abstractionId: result.abstractionId,
            relation: result.relation,
            whyNote: result.whyNote,
            antiAnalogy: result.antiAnalogy,
          );
      setState(() => _selectedIds.remove(capture.id));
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
    final inbox = state.inboxCaptures;
    final chapterMap = {for (final ch in state.chapters) ch.id: ch};
    final selectedCaptures = inbox
        .where((c) => _selectedIds.contains(c.id))
        .toList(growable: false);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: LayoutBuilder(
            builder: (ctx, constraints) {
              final titleBlock = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Инбокс зацепок (${state.wipStatus.inboxCount}/${state.wipStatus.wipLimit})',
                    style: Theme.of(ctx).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Отметьте 2–3 зацепки, чтобы вырастить абстракцию снизу вверх, либо привяжите к существующей.',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ],
              );
              final assembleButton = FilledButton.icon(
                key: const Key('assemble_from_inbox_btn'),
                onPressed: selectedCaptures.isEmpty
                    ? null
                    : () => _assembleAbstraction(selectedCaptures),
                icon: const Icon(Icons.auto_awesome_motion_outlined, size: 18),
                label: Text('Собрать абстракцию (${selectedCaptures.length})'),
              );
              if (constraints.maxWidth >= 600) {
                return Row(
                  children: [
                    Expanded(child: titleBlock),
                    const SizedBox(width: 12),
                    assembleButton,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  titleBlock,
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: assembleButton,
                  ),
                ],
              );
            },
          ),
        ),
        if (state.wipStatus.isLimitReached)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .secondary
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: Theme.of(context).colorScheme.secondary,
                ),
              ),
              child: Text(state.wipStatus.warningMessage!),
            ),
          ),
        const Divider(height: 1),
        Expanded(
          child: inbox.isEmpty
              ? Center(
                  child: Text(
                    'Инбокс пуст — отличная дисциплина чтения.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: inbox.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (ctx, index) {
                    final cap = inbox[index];
                    final ch = chapterMap[cap.chapterId];
                    final isSelected = _selectedIds.contains(cap.id);
                    return Card(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          CheckboxListTile(
                            value: isSelected,
                            controlAffinity: ListTileControlAffinity.leading,
                            onChanged: (checked) {
                              setState(() {
                                if (checked == true) {
                                  _selectedIds.add(cap.id);
                                } else {
                                  _selectedIds.remove(cap.id);
                                }
                              });
                            },
                            title: Text(
                              '${DomainLabels.captureKind(cap.kind)}: ${cap.marginCue}',
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 4),
                                Text(cap.text),
                                if (ch != null) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    '${ch.sourceTitle} • ${ch.title}',
                                    style: Theme.of(ctx).textTheme.bodySmall,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(54, 0, 14, 12),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                OutlinedButton(
                                  onPressed: () => _linkSingleCapture(cap),
                                  child: const Text('Привязать'),
                                ),
                                TextButton(
                                  onPressed: () {
                                    setState(() => _selectedIds.remove(cap.id));
                                    ref
                                        .read(vaultControllerProvider.notifier)
                                        .dropCapture(cap.id);
                                  },
                                  child: const Text('Отбросить'),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
