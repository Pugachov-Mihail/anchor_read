import 'package:anchor_read/app.dart';
import 'package:anchor_read/domain/heuristics/copy_paste_detector.dart';
import 'package:anchor_read/presentation/screens/help_guide_screen.dart';
import 'package:anchor_read/presentation/widgets/highlight_overlap_text.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../data/sqlite_test_helper.dart';
import 'test_fakes.dart';

void main() {
  setUpAll(configureSqliteForTests);

  testWidgets('HighlightOverlapText merges overlapping spans safely including emoji surrogates', (tester) async {
    const sample = '🧠 Важная фраза про снимки версий в базах данных.';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: HighlightOverlapText(
            text: sample,
            spans: [
              OverlapSpan(start: 1, end: 15, matchedText: 'overlap1'),
              OverlapSpan(start: 8, end: 29, matchedText: 'overlap2'),
              OverlapSpan(start: 999, end: 1200, matchedText: 'oob'),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    final selectable = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(selectable.textSpan?.toPlainText(), sample);
  });

  testWidgets('HelpGuideScreen opens via NavigationRail, F1, Ctrl+/ on desktop (900px) and closes cleanly', (tester) async {
    tester.view.physicalSize = const Size(900, 700);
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

    // Open via NavigationRail trailing button.
    await tester.tap(find.byKey(const Key('nav_help_btn')));
    await tester.pumpAndSettle();
    expect(find.byType(HelpGuideScreen), findsOneWidget);
    expect(find.text('1. Быстрый старт (цикл за 5 минут)'), findsWidgets);
    expect(find.text('4. Горячие клавиши (Desktop)'), findsWidgets);

    // Close HelpGuideScreen.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(HelpGuideScreen), findsNothing);

    // Open via F1 hotkey.
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    expect(find.byType(HelpGuideScreen), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(HelpGuideScreen), findsNothing);

    // Open via Ctrl+/ (using PhysicalKeyboardKey.slash so RU layout is covered).
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.period,
      physicalKey: PhysicalKeyboardKey.slash,
    );
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.period,
      physicalKey: PhysicalKeyboardKey.slash,
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byType(HelpGuideScreen), findsOneWidget);
  });

  testWidgets('Mobile (360px) shows Settings & Help icons in AppBar and has no overflow across all 4 tabs', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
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
    expect(tester.takeException(), isNull);

    // Switch across all 4 NavigationBar tabs.
    for (final label in ['Захват', 'Абстракции', 'Читалка', 'Повторение']) {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Overflow on tab $label');
    }

    // Open Settings from mobile AppBar.
    await tester.tap(find.byKey(const Key('mobile_settings_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Настройки и хранилище'), findsWidgets);
    expect(find.byKey(const Key('settings_help_btn')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    // Open HelpGuideScreen from mobile AppBar `?` icon.
    await tester.tap(find.byKey(const Key('mobile_help_btn')));
    await tester.pumpAndSettle();
    expect(find.byType(HelpGuideScreen), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('help_tile_3')));
    await tester.tap(find.byKey(const Key('help_tile_3')));
    await tester.pumpAndSettle();
    expect(find.textContaining('F1'), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(HelpGuideScreen), findsNothing);
  });

  testWidgets('Reader caches last non-empty selection when moving focus to capture form and SelfCheck transfers openQuestion', (tester) async {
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

    testSetup.controller.selectChapter('demo-ch-002');
    await tester.pumpAndSettle();

    // Trigger selection in SelectableText via double-tap and drag, then verify cache persists when tapping capture cue field.
    final selectableFinder = find.byType(SelectableText).first;
    final topLeft = tester.getTopLeft(selectableFinder);
    final gesture = await tester.startGesture(
      topLeft + const Offset(20, 12),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveTo(topLeft + const Offset(190, 12));
    await gesture.up();
    await tester.pumpAndSettle();

    // Moving focus to cue field collapses SelectableText selection cleanly; cache stays intact.
    await tester.tap(find.byKey(const Key('capture_cue_field')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('insert_cached_selection_btn')), findsOneWidget);

    await tester.tap(find.byKey(const Key('insert_cached_selection_btn')));
    await tester.pumpAndSettle();
    final captureField = tester.widget<TextField>(
      find.byKey(const Key('capture_text_field')),
    );
    expect(captureField.controller?.text.trim(), isNotEmpty);

    // Proceed to Blind Closure -> Reveal -> transfer openQuestion to ChapterContractDialog.
    await tester.ensureVisible(find.byKey(const Key('finish_chapter_btn')));
    await tester.tap(find.byKey(const Key('finish_chapter_btn')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('blind_reflection_field')),
      'Собственный пересказ о версионировании снимков.',
    );
    await tester.enterText(
      find.byKey(const Key('blind_open_question_field')),
      'Как чистить старые версии строк?',
    );
    await tester.ensureVisible(
      find.byKey(const Key('blind_save_reflection_btn')),
    );
    await tester.tap(find.byKey(const Key('blind_save_reflection_btn')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const Key('create_chapter_from_open_question_btn')),
    );
    await tester.tap(
      find.byKey(const Key('create_chapter_from_open_question_btn')),
    );
    await tester.pumpAndSettle();

    final preQField = tester.widget<TextField>(
      find.byKey(const Key('chapter_pre_question_field')),
    );
    expect(preQField.controller?.text, 'Как чистить старые версии строк?');
  });
}
