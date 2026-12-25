import 'package:anchor_read/app.dart';
import 'package:anchor_read/domain/entities/entity_link.dart';
import 'package:anchor_read/domain/repositories/settings_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/sqlite_test_helper.dart';
import 'test_fakes.dart';

void main() {
  setUpAll(configureSqliteForTests);

  testWidgets(
    'Validates mandatory pre_question, WIP limit warning, and Review SM-2 flow',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Seed data starts with 1 inbox capture, so wipLimit: 1 triggers soft WIP warning immediately.
      final testSetup = buildTestOverrides(
        initialSettings: const AppSettings(inboxWipLimit: 1),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: testSetup.overrides,
          child: const AnchorReadApp(),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Chapter creation rejects empty pre_question.
      await tester.tap(find.byKey(const Key('new_chapter_btn')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('chapter_title_field')),
        'Глава 3 — Проверка контракта',
      );
      await tester.tap(find.byKey(const Key('create_chapter_submit_btn')));
      await tester.pumpAndSettle();
      expect(
        find.text('Задайте вопрос контракта главы до начала чтения.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('chapter_pre_question_field')),
        'Как работает изоляция?',
      );
      await tester.enterText(
        find.byKey(const Key('chapter_body_field')),
        'Текст третьей главы.',
      );
      await tester.tap(find.byKey(const Key('create_chapter_submit_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Глава 3 — Проверка контракта'), findsWidgets);

      // 2. Soft WIP limit warns when trying to save into Inbox, allows deliberate bypass.
      await tester.enterText(
        find.byKey(const Key('capture_text_field')),
        'Изоляция требует чётких правил отката.',
      );
      await tester.enterText(
        find.byKey(const Key('capture_cue_field')),
        'правила отката',
      );
      await tester.ensureVisible(find.byKey(const Key('capture_save_btn')));
      await tester.tap(find.byKey(const Key('capture_save_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Мягкий WIP-лимит Инбокса'), findsOneWidget);
      await tester.tap(find.byKey(const Key('wip_bypass_btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('правила отката'), findsWidgets);

      // 3. Review SM-2 flow: question shown first, reflection hidden until reveal, then graded.
      await tester.tap(find.text('Повторение'));
      await tester.pumpAndSettle();

      expect(find.text('На сегодня: 2'), findsOneWidget);
      expect(
        find.textContaining('Когда мы перечитываем чужую цитату'),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('review_reveal_btn')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Когда мы перечитываем чужую цитату'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('review_grade_good')));
      await tester.pumpAndSettle();
      expect(find.text('На сегодня: 1'), findsOneWidget);
    },
  );

  testWidgets(
    'Rejects analogy link without anti_analogy in UI dialog',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final testSetup = buildTestOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: testSetup.overrides,
          child: const AnchorReadApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Add a second abstraction so abstraction-to-abstraction linking has a target.
      await testSetup.controller.assembleAbstractionFromCaptures(
        title: 'Неизменяемость данных',
        plainSummary: 'Данные не меняются на месте.',
        boundaries: 'Выше расход памяти.',
        captureIds: const ['demo-cap-003'],
        relationsByCaptureId: const {'demo-cap-003': LinkRelation.supports},
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Абстракции'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('add_abstraction_link_btn')),
      );
      await tester.tap(find.byKey(const Key('add_abstraction_link_btn')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('link_relation_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Аналогия (analogy)').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('link_submit_btn')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Для связи типа «Аналогия» обязательно укажите, где эта аналогия врёт.',
        ),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('link_anti_analogy_field')),
        'В отличие от Git, база удаляет старые версии.',
      );
      await tester.tap(find.byKey(const Key('link_submit_btn')));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('В отличие от Git, база удаляет старые версии.'),
        findsOneWidget,
      );
    },
  );
}
