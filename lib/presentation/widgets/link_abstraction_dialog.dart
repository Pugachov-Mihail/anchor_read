import 'package:material_ui/material_ui.dart';

import '../../domain/entities/abstraction.dart';
import '../../domain/entities/entity_link.dart';
import '../theme/domain_labels.dart';

/// Output returned by [LinkAbstractionDialog].
class LinkDialogResult {
  const LinkDialogResult({
    required this.abstractionId,
    required this.relation,
    this.whyNote,
    this.antiAnalogy,
  });

  final String abstractionId;
  final LinkRelation relation;
  final String? whyNote;
  final String? antiAnalogy;
}

/// Modal dialog for linking an entity to an abstraction with mandatory
/// `anti_analogy` enforcement when `relation == LinkRelation.analogy`.
class LinkAbstractionDialog extends StatefulWidget {
  const LinkAbstractionDialog({
    super.key,
    required this.abstractions,
    this.initialAbstractionId,
    this.title = 'Привязать к абстракции',
  });

  final List<Abstraction> abstractions;
  final String? initialAbstractionId;
  final String title;

  @override
  State<LinkAbstractionDialog> createState() => _LinkAbstractionDialogState();
}

class _LinkAbstractionDialogState extends State<LinkAbstractionDialog> {
  late String _selectedAbsId;
  LinkRelation _relation = LinkRelation.supports;
  final _whyController = TextEditingController();
  final _antiAnalogyController = TextEditingController();
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _selectedAbsId = widget.initialAbstractionId ??
        (widget.abstractions.isNotEmpty ? widget.abstractions.first.id : '');
  }

  @override
  void dispose() {
    _whyController.dispose();
    _antiAnalogyController.dispose();
    super.dispose();
  }

  void _submit() {
    if (_selectedAbsId.isEmpty) {
      setState(() => _errorText = 'Выберите абстракцию.');
      return;
    }
    if (_relation == LinkRelation.analogy &&
        _antiAnalogyController.text.trim().isEmpty) {
      setState(
        () => _errorText =
            'Для связи типа «Аналогия» обязательно укажите, где эта аналогия врёт.',
      );
      return;
    }

    Navigator.of(context).pop(
      LinkDialogResult(
        abstractionId: _selectedAbsId,
        relation: _relation,
        whyNote: _whyController.text.trim(),
        antiAnalogy: _relation == LinkRelation.analogy
            ? _antiAnalogyController.text.trim()
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _selectedAbsId.isEmpty ? null : _selectedAbsId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Абстракция'),
                items: [
                  for (final abs in widget.abstractions)
                    DropdownMenuItem(
                      value: abs.id,
                      child: Text(abs.title, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _selectedAbsId = value);
                  }
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<LinkRelation>(
                key: const Key('link_relation_dropdown'),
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
                onChanged: (value) {
                  if (value != null) {
                    setState(() {
                      _relation = value;
                      _errorText = null;
                    });
                  }
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _whyController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Пояснение связи (почему)',
                  hintText: 'Как этот фрагмент усиливает или уточняет идею?',
                ),
              ),
              if (_relation == LinkRelation.analogy) ...[
                const SizedBox(height: 12),
                TextField(
                  key: const Key('link_anti_analogy_field'),
                  controller: _antiAnalogyController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Где эта аналогия врёт (обязательно) *',
                    hintText: 'Укажите ключевое ограничение или расхождение...',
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
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton(
          key: const Key('link_submit_btn'),
          onPressed: _submit,
          child: const Text('Создать связь'),
        ),
      ],
    );
  }
}
