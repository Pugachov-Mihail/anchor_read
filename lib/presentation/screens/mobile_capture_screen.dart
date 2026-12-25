import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/providers.dart';
import '../widgets/capture_form_panel.dart';

/// Mobile quick-capture tab for recording quotes or definitions from physical
/// books straight into the Inbox.
class MobileCaptureScreen extends ConsumerWidget {
  const MobileCaptureScreen({
    super.key,
    required this.onNavigateToReader,
  });

  final VoidCallback onNavigateToReader;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(vaultControllerProvider);
    final selectedChapter = state.selectedChapter;

    if (selectedChapter == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Сначала создайте источник и главу в разделе «Читалка».'),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: onNavigateToReader,
                child: const Text('Перейти к читалке'),
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Быстрый захват',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 6),
          Text(
            'Инбокс: ${state.wipStatus.inboxCount}/${state.wipStatus.wipLimit}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: selectedChapter.id,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Глава-источник'),
            items: [
              for (final ch in state.chapters)
                DropdownMenuItem(
                  value: ch.id,
                  child: Text(
                    '${ch.sourceTitle}: ${ch.title}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (id) {
              if (id != null) {
                ref.read(vaultControllerProvider.notifier).selectChapter(id);
              }
            },
          ),
          const SizedBox(height: 14),
          CaptureFormPanel(
            chapterId: selectedChapter.id,
            abstractions: state.abstractions,
          ),
        ],
      ),
    );
  }
}
