import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'presentation/shell/adaptive_shell.dart';
import 'presentation/state/providers.dart';
import 'presentation/theme/app_theme.dart';

/// Root application widget configuring editorial light/dark themes and shell.
class AnchorReadApp extends ConsumerWidget {
  const AnchorReadApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = ref.watch(
      vaultControllerProvider.select((s) => s.settings.isDarkTheme),
    );

    return MaterialApp(
      title: 'AnchorRead',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
      home: const AdaptiveShell(),
    );
  }
}
