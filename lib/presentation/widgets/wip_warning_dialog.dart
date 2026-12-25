import 'package:material_ui/material_ui.dart';

import '../../domain/heuristics/wip_limit_policy.dart';

/// Choice returned by [WipWarningDialog].
enum WipDialogAction {
  goToInbox,
  bypassAndSave,
  cancel,
}

/// Non-blocking soft WIP limit warning surfaced when inbox captures >= threshold.
class WipWarningDialog extends StatelessWidget {
  const WipWarningDialog({
    super.key,
    required this.wipStatus,
    required this.onDropCapture,
  });

  final WipLimitStatus wipStatus;
  final Future<void> Function(String captureId) onDropCapture;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Мягкий WIP-лимит Инбокса'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              wipStatus.warningMessage ??
                  'В Инбоксе накопилось много неразобранных зацепок.',
            ),
            if (wipStatus.oldestInboxCaptures.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Самые старые зацепки в Инбоксе:',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              for (final cap in wipStatus.oldestInboxCaptures)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    dense: true,
                    title: Text(cap.marginCue),
                    subtitle: Text(
                      cap.text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: TextButton(
                      onPressed: () async {
                        await onDropCapture(cap.id);
                        if (context.mounted) {
                          Navigator.of(context).pop(WipDialogAction.cancel);
                        }
                      },
                      child: const Text('Отбросить'),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(WipDialogAction.cancel),
          child: const Text('Отмена'),
        ),
        OutlinedButton(
          onPressed: () =>
              Navigator.of(context).pop(WipDialogAction.goToInbox),
          child: const Text('Разобрать Инбокс'),
        ),
        FilledButton(
          key: const Key('wip_bypass_btn'),
          onPressed: () =>
              Navigator.of(context).pop(WipDialogAction.bypassAndSave),
          child: const Text('Сохранить осознанно'),
        ),
      ],
    );
  }
}
