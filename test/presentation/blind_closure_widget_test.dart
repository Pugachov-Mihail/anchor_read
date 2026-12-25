import 'package:anchor_read/app.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/sqlite_test_helper.dart';
import 'test_fakes.dart';

void main() {
  setUpAll(configureSqliteForTests);

  testWidgets(
    'BlindClosureScreen hides chapter body and capture text until reflection is saved',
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

      // Switch to demo chapter 2 (open reading chapter with an inbox capture).
      testSetup.controller.selectChapter('demo-ch-002');
      await tester.pumpAndSettle();

      expect(
        find.textContaining('В базах данных параллельное чтение'),
        findsOneWidget,
      );

      // Enter Blind Closure mode.
      await tester.ensureVisible(find.byKey(const Key('finish_chapter_btn')));
      await tester.tap(find.byKey(const Key('finish_chapter_btn')));
      await tester.pumpAndSettle();

      // Contract question and margin cue are visible; body and capture text are strictly hidden.
      expect(
        find.textContaining('Как база данных разрешает одновременное чтение'),
        findsOneWidget,
      );
      expect(find.text('читатели не ждут писателей'), findsOneWidget);
      expect(
        find.textContaining('В базах данных параллельное чтение'),
        findsNothing,
      );
      expect(
        find.textContaining('многоверсионное управление конкурентным доступом'),
        findsNothing,
      );

      // Write own reflection and save.
      await tester.enterText(
        find.byKey(const Key('blind_reflection_field')),
        'Читающие потоки берут старый снимок данных, пока пишущие создают новую версию строки отдельно.',
      );
      await tester.ensureVisible(
        find.byKey(const Key('blind_save_reflection_btn')),
      );
      await tester.tap(find.byKey(const Key('blind_save_reflection_btn')));
      await tester.pumpAndSettle();

      // Reveal screen now discloses the saved capture text.
      expect(
        find.textContaining('многоверсионное управление конкурентным доступом'),
        findsOneWidget,
      );
      expect(find.textContaining('Пересечение с цитатами:'), findsOneWidget);
    },
  );
}
