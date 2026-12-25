import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/providers.dart';

/// Vault storage, thresholds, theme, index rebuild, and demo reset settings.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key, this.onOpenHelp});

  final VoidCallback? onOpenHelp;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(vaultControllerProvider);
    final controller = ref.read(vaultControllerProvider.notifier);
    final settings = state.settings;
    final theme = Theme.of(context);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Настройки и хранилище',
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Папка Markdown-хранилища (Local-First)',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        state.vaultPath.isEmpty
                            ? 'Не выбрана'
                            : state.vaultPath,
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          OutlinedButton.icon(
                            onPressed: controller.chooseVaultDirectory,
                            icon: const Icon(Icons.folder_open),
                            label: const Text('Выбрать папку хранилища'),
                          ),
                          FilledButton.icon(
                            key: const Key('rebuild_index_btn'),
                            onPressed: controller.rebuildIndexFromMarkdown,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Пересобрать индекс из Markdown'),
                          ),
                          OutlinedButton.icon(
                            key: const Key('reset_demo_btn'),
                            onPressed: controller.resetDemoData,
                            icon: const Icon(Icons.restore),
                            label: const Text('Сбросить демо-данные'),
                          ),
                          if (onOpenHelp != null)
                            OutlinedButton.icon(
                              key: const Key('settings_help_btn'),
                              onPressed: onOpenHelp,
                              icon: const Icon(Icons.help_outline),
                              label: const Text('Открыть инструкцию'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (state.loadWarnings.isNotEmpty) ...[
                const SizedBox(height: 14),
                Card(
                  color: theme.colorScheme.secondary.withValues(alpha: 0.1),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              color: theme.colorScheme.secondary,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Предупреждения при чтении хранилища (${state.loadWarnings.length})',
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        for (final warning in state.loadWarnings)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '• $warning',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Параметры активного чтения',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Мягкая тёмная тема'),
                        value: settings.isDarkTheme,
                        onChanged: (v) =>
                            controller.updateSettings(isDarkTheme: v),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Мягкий WIP-лимит Инбокса: ${settings.inboxWipLimit} зацепок',
                      ),
                      Slider(
                        value: settings.inboxWipLimit.toDouble().clamp(1, 20),
                        min: 1,
                        max: 20,
                        divisions: 19,
                        label: '${settings.inboxWipLimit}',
                        onChanged: (v) => controller.updateSettings(
                          inboxWipLimit: v.round(),
                        ),
                      ),
                      Text(
                        'Порог детектора копипаста: ${(settings.copyPasteThreshold * 100).round()}%',
                      ),
                      Slider(
                        value: settings.copyPasteThreshold.clamp(0.2, 0.8),
                        min: 0.2,
                        max: 0.8,
                        divisions: 12,
                        label: '${(settings.copyPasteThreshold * 100).round()}%',
                        onChanged: (v) => controller.updateSettings(
                          copyPasteThreshold:
                              double.parse(v.toStringAsFixed(2)),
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
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Состояние индекса',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Источников: ${state.sources.length} • Глав: ${state.chapters.length} • Зацепок: ${state.captures.length} • Абстракций: ${state.abstractions.length} • Связей: ${state.links.length}',
                        style: theme.textTheme.bodySmall,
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
}
