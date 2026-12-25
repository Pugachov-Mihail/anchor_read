import 'package:material_ui/material_ui.dart';

import '../../domain/entities/capture.dart';
import '../../domain/heuristics/copy_paste_detector.dart';
import '../../domain/heuristics/wip_limit_policy.dart';
import '../../domain/repositories/settings_repository.dart';

/// Built-in offline Russian user manual explaining AnchorRead's active-reading
/// workflow, heuristics, keyboard shortcuts, and Obsidian-compatible vault.
class HelpGuideScreen extends StatefulWidget {
  const HelpGuideScreen({
    super.key,
    this.settings = const AppSettings(),
  });

  final AppSettings settings;

  @override
  State<HelpGuideScreen> createState() => _HelpGuideScreenState();
}

class _HelpGuideScreenState extends State<HelpGuideScreen> {
  static const double _desktopBreakpoint = 900.0;

  late final List<GlobalKey> _sectionKeys = List<GlobalKey>.generate(
    6,
    (_) => GlobalKey(),
  );
  int _selectedSection = 0;

  static const List<({String title, IconData icon})> _sectionMeta = [
    (
      title: '1. Быстрый старт (цикл за 5 минут)',
      icon: Icons.play_circle_outline,
    ),
    (
      title: '2. Как устроен каждый экран',
      icon: Icons.dashboard_outlined,
    ),
    (
      title: '3. Что работает «под капотом» (без ИИ)',
      icon: Icons.psychology_outlined,
    ),
    (
      title: '4. Горячие клавиши (Desktop)',
      icon: Icons.keyboard_outlined,
    ),
    (
      title: '5. Хранилище, Markdown и Obsidian',
      icon: Icons.folder_copy_outlined,
    ),
    (
      title: '6. Частые вопросы',
      icon: Icons.help_outline,
    ),
  ];

  void _scrollToSection(int index) {
    setState(() => _selectedSection = index);
    final targetContext = _sectionKeys[index].currentContext;
    if (targetContext != null) {
      Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.sizeOf(context).width >= _desktopBreakpoint;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Инструкция AnchorRead'),
      ),
      body: isDesktop ? _buildDesktopBody(context) : _buildMobileBody(context),
    );
  }

  Widget _buildDesktopBody(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 260,
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
            itemCount: _sectionMeta.length,
            itemBuilder: (ctx, idx) {
              final item = _sectionMeta[idx];
              final selected = _selectedSection == idx;
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: ListTile(
                  key: Key('help_nav_$idx'),
                  dense: true,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  selected: selected,
                  selectedTileColor: theme.colorScheme.primaryContainer
                      .withValues(alpha: 0.45),
                  leading: Icon(item.icon, size: 18),
                  title: Text(
                    item.title,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  onTap: () => _scrollToSection(idx),
                ),
              );
            },
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 22),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 740),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildIntroHeader(context),
                    const SizedBox(height: 18),
                    for (var i = 0; i < _sectionMeta.length; i++) ...[
                      Card(
                        key: _sectionKeys[i],
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    _sectionMeta[i].icon,
                                    size: 20,
                                    color: theme.colorScheme.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _sectionMeta[i].title,
                                      style: theme.textTheme.titleMedium,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              _buildSectionContent(context, i),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMobileBody(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildIntroHeader(context),
          const SizedBox(height: 14),
          for (var i = 0; i < _sectionMeta.length; i++)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                key: Key('help_tile_$i'),
                initiallyExpanded: i == 0,
                leading: Icon(
                  _sectionMeta[i].icon,
                  color: theme.colorScheme.primary,
                ),
                title: Text(
                  _sectionMeta[i].title,
                  style: theme.textTheme.titleSmall,
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildSectionContent(context, i),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildIntroHeader(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'AnchorRead: чтение через активное осмысление',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Приложение не позволяет превращать заметки в склад цитат: сначала вопрос к главе, затем ограниченный захват с коротким крючком, вывод по памяти со скрытым текстом и честная самопроверка с интервальным повторением.',
            style: theme.textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }

  Widget _buildSectionContent(BuildContext context, int index) {
    return switch (index) {
      0 => _buildQuickStart(context),
      1 => _buildScreensGuide(context),
      2 => _buildHeuristicsGuide(context),
      3 => _buildHotkeysGuide(context),
      4 => _buildVaultGuide(context),
      _ => _buildFaqGuide(context),
    };
  }

  Widget _buildQuickStart(BuildContext context) {
    const steps = [
      (
        '1. Контракт главы',
        'Откройте источник и нажмите «Новая глава». Обязательно задайте главный вопрос до чтения (и при желании гипотезу с уверенностью 1–5).',
      ),
      (
        '2. Чтение и зацепки',
        'Читайте текст в «Читалке» и сохраняйте только «Цитата» или «Определение» с обязательным коротким крючком «зачем сохранил» (до $maxMarginCueLength символов).',
      ),
      (
        '3. Инбокс и абстракции',
        'Разбирайте «Инбокс»: отмечайте 2–3 зацепки и собирайте новую абстракцию либо привязывайте фрагмент к существующей карточке идеи.',
      ),
      (
        '4. Слепое закрытие',
        'Нажмите «Завершить главу»: текст главы и сохранённые цитаты полностью скроются. Напишите вывод своими словами по памяти и оставьте открытый вопрос.',
      ),
      (
        '5. Самопроверка',
        'После нажатия «Сохранить вывод» откроются зацепки, подсветка дословных совпадений, подсказка по терминам, чек-лист из 4 пунктов и похожие абстракции.',
      ),
      (
        '6. Повторение',
        'На вкладке «Повторение» сначала вспомните ответ на вопрос главы или объясните абстракцию своими словами, затем раскройте свой вывод и выберите оценку SM-2.',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final step in steps)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.check_circle_outline,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        step.$1,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(step.$2),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildScreensGuide(BuildContext context) {
    final blocks = [
      (
        'Читалка',
        'Поддерживает вставку чистого текста или Markdown и кнопку «Импорт .md/.txt». Выделяйте фрагмент мышью (через контекстное меню «Сохранить как цитату» / «Сохранить как определение» либо чип «Вставить фрагмент» над формой захвата) или включите режим «По абзацам» для захвата в один клик. Поле «Крючок» ограничено $maxMarginCueLength символами, чтобы фиксировать суть заметки.',
      ),
      (
        'Инбокс и WIP-лимит',
        'Сюда попадают неразобранные зацепки. По умолчанию действует мягкий порог ${WipLimitPolicy.defaultLimit} зацепок (сейчас настроено: ${widget.settings.inboxWipLimit}). При достижении лимита приложение предлагает осмыслить или отбросить 1–2 старых фрагмента (с возможностью осознанно продолжить без потери мысли). Отметьте 2–3 зацепки и нажмите «Собрать абстракцию», чтобы создать концепт снизу вверх.',
      ),
      (
        'Абстракции и связи',
        'Карточки идей проходят 3 уровня зрелости:\n'
            '• Черновик — менее 2 связей, нет своего пересказа или нет примера.\n'
            '• Набросок — есть суть и пример, но связь только с 1 источником, не заполнены границы или не снят жаргонный перекос.\n'
            '• Устойчивая — заполнены «Суть своими словами» и «Границы применимости», есть живой собственный пример (чек-лист самопроверки: флаг + непустое описание), нет неснятого жаргонного перекоса и есть связи минимум с 2 разными источниками.\n'
            'Поддерживаются связи: «Пример», «Подтверждает», «Противоречит», «Граница применимости» и «Аналогия». Для типа «Аналогия» поле «Где эта аналогия врёт» строго обязательно.',
      ),
      (
        'Слепое закрытие',
        'Экран намеренно скрывает исходный текст главы, полные цитаты, определения и даже подсказки детектора копипаста до нажатия «Сохранить вывод». На экране остаются только вопрос контракта, исходная гипотеза, ваши короткие крючки и имена привязанных абстракций — это тренирует честное припоминание.',
      ),
      (
        'Самопроверка',
        'Слева показывает ваш вывод с цветовой подсветкой фраз, близких к зацепкам, и результат проверки терминов. Справа — сохранённые фрагменты, чек-лист из 4 пунктов (живой пример, границы применимости, объяснение без главного термина, открытый вопрос) и блок «Похожие абстракции для быстрой привязки». Из открытого вопроса можно в один клик создать следующую главу кнопкой «Создать главу по этому вопросу».',
      ),
      (
        'Повторение',
        'Показывает вопрос главы или запрос абстракции («объясни без главного термина, приведи пример и границу») и поле для чернового припоминания. После кнопки «Показать мой вывод» выберите оценку SM-2:\n'
            '• Снова — сброс повторений, следующий показ через 1 день.\n'
            '• Сложно — 1 день при первом успехе, затем 2 дня и постепенный рост (коэф. 1.2).\n'
            '• Хорошо — 1 день -> 3 дня -> умножение интервала на фактор лёгкости (по умолчанию 2.5).\n'
            '• Легко — 4 дня -> 6 дней -> ускоренный рост интервала.',
      ),
      (
        'Работа с PDF',
        'Кнопка «Импорт PDF» создаёт источник в одном из двух режимов: копирование в папку хранилища (assets/pdf) или ссылка на внешний файл, и сразу оценивает качество текстового слоя на выборке страниц. '
            'Поле «Смещение страниц (offset)» переводит номер страницы PDF в печатную нумерацию книги (при PDF стр. <= offset книжная страница не выводится). '
            'Если PDF имеет оглавление, главы можно импортировать пакетом и при желании отложить формулировку вопроса контракта до открытия каждой главы (до заполнения вопроса захват зацепок и слепое закрытие заблокированы).\n'
            'Приложение автоматически подставляет системные и резервные кириллические шрифты (для не-встроенных Type1/TrueType-документов). '
            'В тулбаре доступны переключатель режимов «PDF | Текст» (удобное чтение и захват из очищенного текстового слоя, плюс ручной переключатель «Исправить кодировку CP1251» при битой Latin-1 кодировке), кнопка «Диагностика» («Хороший», «Шумный», «Битая кодировка», «Похоже на скан»), склейка переносов и выгрузка фрагмента в Markdown-главу.',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final block in blocks)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(block.$1, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 3),
                Text(block.$2),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildHeuristicsGuide(BuildContext context) {
    final defaultPct = (CopyPasteDetector.defaultThreshold * 100).round();
    final activePct = (widget.settings.copyPasteThreshold * 100).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'AnchorRead работает полностью офлайн, без облака, аккаунтов и LLM/нейросетей. Все подсказки строятся на прозрачной математике:',
        ),
        const SizedBox(height: 10),
        Text(
          '• RU/EN нормализатор и стеммер: приводит слова к нижнему регистру, заменяет «ё» на «е», убирает стоп-слова и окончания, чтобы формы «транзакция / транзакции» и «сущность / сущностям / сущностью» совпадали.',
        ),
        const SizedBox(height: 6),
        Text(
          '• Детектор копипаста: сравнивает вывод со всеми зацепками главы по нормализованным биграммам и триграммам. При доле совпадений от $defaultPct% (сейчас в настройках: $activePct%) показывает мягкую подсветку и совет переформулировать своими словами.',
        ),
        const SizedBox(height: 6),
        const Text(
          '• Индикатор жаргонного перекоса: извлекает термины и аббревиатуры из сохранённых определений. Если они встречаются в выводе, но собственный живой пример не добавлен, карточка не повысится до «Устойчивой».',
        ),
        const SizedBox(height: 6),
        const Text(
          '• Подбор похожих абстракций: объединяет полнотекстовый поиск SQLite FTS5 (BM25) и 2-hop обход графа связей внутри того же источника.',
        ),
        const SizedBox(height: 8),
        Text(
          'Порог WIP-лимита Инбокса, порог детектора копипаста и светлая/тёмная тема настраиваются на экране «Настройки и хранилище».',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _buildHotkeysGuide(BuildContext context) {
    const shortcuts = [
      ('F1', 'Открыть встроенную инструкцию (основная клавиша)'),
      ('Ctrl + /', 'Дополнительная комбинация для открытия инструкции'),
      ('Alt + 1 .. 5', 'Переключение разделов: Читалка, Инбокс, Абстракции, Повторение, Хранилище'),
      ('Ctrl + Shift + R', 'Быстрый переход на экран «Повторение»'),
      ('Ctrl + Shift + C', 'Открыть «Читалку» к форме быстрого захвата'),
      ('Ctrl + Shift + E', 'Открыть «Слепое закрытие» выбранной главы'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in shortcuts)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _ShortcutChip(label: item.$1),
                Text(item.$2),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildVaultGuide(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Единственный источник истины — папка с обычными Markdown-файлами (UTF-8) и YAML frontmatter:\n'
          '• sources/<source_slug>.md — источники\n'
          '• chapters/<source_slug>__<chapter_slug>.md — главы, зацепки, выводы, чек-лист самопроверки и текст\n'
          '• abstractions/<abstraction_slug>.md — карточки абстракций и расписание повторений',
        ),
        SizedBox(height: 8),
        Text(
          '• Совместимость с Obsidian: связи пишутся вики-ссылками [[Название абстракции]], а пользовательские блоки текста защищены системными HTML-комментариями.',
        ),
        SizedBox(height: 6),
        Text(
          '• После ручной правки файлов в Obsidian или другом редакторе откройте «Настройки и хранилище» и нажмите «Пересобрать индекс из Markdown» — локальный кэш SQLite FTS5 обновится без потери данных.',
        ),
        SizedBox(height: 6),
        Text(
          '• Повреждённые или посторонние .md-файлы без поля id безопасно пропускаются при чтении (никогда не удаляются автоматически), а список предупреждений выводится на экране «Хранилище».',
        ),
        SizedBox(height: 6),
        Text(
          '• Кнопка «Сбросить демо-данные» удаляет и заново создаёт только сущности с префиксом demo-, не затрагивая ваши собственные источники, главы и абстракции.',
        ),
      ],
    );
  }

  Widget _buildFaqGuide(BuildContext context) {
    const qa = [
      (
        'Инбокс переполнен — приложение мешает читать дальше?',
        'Нет. WIP-лимит мягкий: при превышении порога появляется предупреждение с предложением разобрать 1–2 старые зацепки, но кнопку «Продолжить всё равно» можно нажать в любой момент.',
      ),
      (
        'Не хочется придумывать абстракцию с первой же цитаты.',
        'Оставляйте зацепки в «Инбоксе» (привязка к абстракции при захвате необязательна). Как только в Инбоксе накопится 2–3 близкие мысли, отметьте их галочками и соберите общую абстракцию снизу вверх.',
      ),
      (
        'При клике в поле «Крючок» сбросилось выделение в тексте.',
        'Читалка автоматически запоминает последний непустой выделенный фрагмент. Над формой «Быстрый захват» появится чип «Вставить фрагмент» — нажмите его, либо переключите тумблер «По абзацам».',
      ),
      (
        'Я отредактировал файл в Obsidian, и он перестал открываться.',
        'Проверьте предупреждения на экране «Настройки и хранилище»: повреждённый файл не удаляется, а остальные заметки продолжают работать. Чаще всего достаточно восстановить закрывающий дефис `---` в шапке YAML или поле `anti_analogy` у связи типа `analogy`.',
      ),
      (
        'С чего начать при чтении новой книги?',
        'Нажмите «Источник» в «Читалке», создайте книгу и сразу добавьте первую главу с конкретным вопросом контракта («Что именно я хочу понять из этой главы?»).',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in qa)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.$1, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(item.$2),
              ],
            ),
          ),
      ],
    );
  }
}

class _ShortcutChip extends StatelessWidget {
  const _ShortcutChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: theme.colorScheme.outlineVariant,
        ),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          fontFamily: 'monospace',
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
