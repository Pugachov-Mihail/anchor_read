import 'package:anchor_read/app.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'data/sqlite_test_helper.dart';
import 'presentation/test_fakes.dart';

void main() {
  setUpAll(configureSqliteForTests);

  testWidgets('Switches to 4-tab NavigationBar below 900px breakpoint', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 844);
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

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.text('Повторение'), findsOneWidget);
    expect(find.text('Захват'), findsOneWidget);
    expect(find.text('Абстракции'), findsOneWidget);
    expect(find.text('Читалка'), findsOneWidget);
  });
}
