import '../../domain/entities/abstraction.dart';
import '../../domain/entities/capture.dart';
import '../../domain/entities/chapter.dart';
import '../../domain/entities/entity_link.dart';
import '../../domain/entities/reflection.dart';
import '../../domain/entities/review_card.dart';
import '../../domain/entities/source.dart';
import '../../domain/repositories/vault_repository.dart';

/// Creates and resets initial educational demo content prefixed with `demo-`
/// so user-created notes are never touched on demo reset.
class SeedDataService {
  const SeedDataService();

  static const String demoPrefix = 'demo-';

  Future<void> seedIfEmpty(VaultRepository vault) async {
    final snapshot = await vault.loadAll();
    if (snapshot.sources.isNotEmpty ||
        snapshot.chapters.isNotEmpty ||
        snapshot.abstractions.isNotEmpty) {
      return;
    }
    await writeDemoData(vault);
  }

  Future<void> resetDemoData(VaultRepository vault) async {
    await vault.deleteEntitiesWithIdPrefix(demoPrefix);
    await writeDemoData(vault);
  }

  Future<void> writeDemoData(VaultRepository vault, {DateTime? now}) async {
    final localNow = now ?? DateTime.now();
    final today = DateTime.utc(localNow.year, localNow.month, localNow.day);

    final source = Source(
      id: 'demo-src-001',
      title: 'Демо: Принципы обучения и систем',
      author: 'Учебное пособие AnchorRead',
      createdAt: _seedCreatedAt,
    );

    final abstraction = Abstraction(
      id: 'demo-abs-001',
      title: 'Эффект тестирования и границы моделей',
      plainSummary:
          'Попытка вспомнить ответ без подсказки укрепляет память сильнее повторного чтения, но сама модель работает только в очерченных границах.',
      boundaries:
          'Без обратной связи и проверки ошибок припоминание закрепляет заблуждения.',
      maturity: AbstractionMaturity.draft,
      createdAt: _seedCreatedAt,
      updatedAt: _seedCreatedAt,
    );

    final chapterOne = Chapter(
      id: 'demo-ch-001',
      sourceId: source.id,
      sourceTitle: source.title,
      title: 'Глава 1 — Почему перечитывание создаёт иллюзию понимания',
      body:
          'Пассивное перечитывание подсвеченных цитат повышает беглость узнавания текста, но не тренирует извлечение идеи из памяти. '
          'Эффект тестирования показывает: короткое усилие по припоминанию до открытия ответа выявляет пробелы в понимании. '
          'При этом активное припоминание требует честной проверки границ применимости: если пропустить этап сверки с источником, можно закрепить неверную догадку.',
      status: ChapterStatus.distilled,
      preQuestion:
          'Почему перечитывание выделенных цитат слабо переносится в реальное понимание?',
      preGuess: 'Возможно, мозг просто скучает и отвлекается при втором чтении.',
      confidenceBefore: 3,
      surpriseLevel: SurpriseLevel.surprised,
      createdAt: _seedCreatedAt,
      updatedAt: _seedCreatedAt,
    );

    final chapterOneCaptures = [
      Capture(
        id: 'demo-cap-001',
        chapterId: chapterOne.id,
        kind: CaptureKind.definition,
        text:
            'Эффект тестирования — рост долговременного удержания знаний за счёт активного извлечения из памяти вместо пассивного пересмотра.',
        marginCue: 'припоминание сильнее узнавания',
        status: CaptureStatus.distilled,
        abstractionId: abstraction.id,
        createdAt: _seedCreatedAt,
      ),
      Capture(
        id: 'demo-cap-002',
        chapterId: chapterOne.id,
        kind: CaptureKind.quote,
        text:
            'Беглость узнавания текста создаёт ложное чувство владения материалом.',
        marginCue: 'узнавание != понимание',
        status: CaptureStatus.distilled,
        abstractionId: abstraction.id,
        createdAt: _seedCreatedAt,
      ),
    ];

    final chapterOneLinks = [
      EntityLink(
        id: 'demo-lnk-001',
        fromType: LinkEndpointType.chapter,
        fromId: chapterOne.id,
        toType: LinkEndpointType.abstraction,
        toId: abstraction.id,
        relation: LinkRelation.supports,
        whyNote: 'Объясняет пользу слепого закрытия главы.',
        createdAt: _seedCreatedAt,
      ),
    ];

    final chapterOneReflection = Reflection(
      id: 'demo-refl-001',
      chapterId: chapterOne.id,
      userText:
          'Когда мы перечитываем чужую цитату, глаза легко узнают знакомые слова, но память не учится восстанавливать мысль с нуля. Слепое закрытие заставляет честно обнаружить дыры до сверки с текстом.',
      overlapRatio: 0.14,
      hasOwnExample: true,
      exampleNote: 'Пересказ схемы алгоритма на чистом листе перед собеседованием.',
      preservedConstraints: true,
      boundaryNote:
          'Нужна обязательная самопроверка после ответа, чтобы не закрепить ошибку.',
      explainableWithoutJargon: true,
      openQuestion: 'Как подбирать оптимальный вопрос до чтения новой темы?',
      createdAt: _seedCreatedAt,
    );

    final chapterOneReviewCard = ReviewCard(
      id: 'demo-rev-ch-001',
      targetType: ReviewTargetType.chapter,
      targetId: chapterOne.id,
      promptType: ReviewPromptType.chapterQuestion,
      nextDueAt: today,
      intervalDays: 1,
      easeFactor: 2.5,
      repetitions: 0,
    );

    final chapterTwo = Chapter(
      id: 'demo-ch-002',
      sourceId: source.id,
      sourceTitle: source.title,
      title: 'Глава 2 — Изоляция транзакций и согласованность снимков',
      body:
          'В базах данных параллельное чтение и запись часто конфликтуют. '
          'Механизм MVCC хранит несколько версий строки: каждая транзакция читает согласованный снимок состояния на момент своего старта, поэтому читатели не ждут писателей.\n\n'
          'Однако снимки не отменяют конкуренции полностью: если две транзакции одновременно пытаются изменить одну и ту же строку, система всё равно применяет блокировку или откатывает одну из них. '
          'Кроме того, длинные читающие транзакции удерживают старые версии строк и повышают нагрузку на очистку памяти.',
      status: ChapterStatus.reading,
      preQuestion:
          'Как база данных разрешает одновременное чтение отчётов и запись заказов без общей блокировки?',
      preGuess: 'Ставит короткие блокировки на отдельные строки.',
      confidenceBefore: 3,
      createdAt: _seedCreatedAt,
      updatedAt: _seedCreatedAt,
    );

    final chapterTwoCaptures = [
      Capture(
        id: 'demo-cap-003',
        chapterId: chapterTwo.id,
        kind: CaptureKind.definition,
        text:
            'MVCC — многоверсионное управление конкурентным доступом, при котором каждая транзакция читает снимок данных на момент старта.',
        marginCue: 'читатели не ждут писателей',
        status: CaptureStatus.inbox,
        createdAt: _seedCreatedAt,
      ),
    ];

    final abstractionReviewCard = ReviewCard(
      id: 'demo-rev-abs-001',
      targetType: ReviewTargetType.abstraction,
      targetId: abstraction.id,
      promptType: ReviewPromptType.abstractionExplain,
      nextDueAt: today,
      intervalDays: 1,
      easeFactor: 2.5,
      repetitions: 0,
    );

    await vault.saveSource(source);
    await vault.saveAbstraction(
      abstraction: abstraction,
      outgoingLinks: const [],
      allAbstractions: [abstraction],
      reviewCard: abstractionReviewCard,
    );
    await vault.saveChapter(
      chapter: chapterOne,
      captures: chapterOneCaptures,
      outgoingLinks: chapterOneLinks,
      allAbstractions: [abstraction],
      reflection: chapterOneReflection,
      reviewCard: chapterOneReviewCard,
    );
    await vault.saveChapter(
      chapter: chapterTwo,
      captures: chapterTwoCaptures,
      outgoingLinks: const [],
      allAbstractions: [abstraction],
    );
  }

  static final DateTime _seedCreatedAt = DateTime.utc(2026, 12, 20, 10, 0);
}
