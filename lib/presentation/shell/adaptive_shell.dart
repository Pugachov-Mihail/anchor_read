import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/repositories/settings_repository.dart';
import '../screens/abstractions_screen.dart';
import '../screens/help_guide_screen.dart';
import '../screens/inbox_screen.dart';
import '../screens/mobile_capture_screen.dart';
import '../screens/reader_workspace_screen.dart';
import '../screens/review_screen.dart';
import '../screens/settings_screen.dart';
import '../state/providers.dart';
import '../state/vault_state.dart';

/// Responsive application shell switching between Desktop (`NavigationRail`
/// with 5 tabs) and Mobile (`NavigationBar` with 4 tabs) at `900 px`.
class AdaptiveShell extends ConsumerStatefulWidget {
  const AdaptiveShell({super.key});

  static const double desktopBreakpoint = 900.0;

  @override
  ConsumerState<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends ConsumerState<AdaptiveShell> {
  int _desktopIndex = 0;
  int _mobileIndex = 0;

  final ValueNotifier<int> _focusCaptureSignal = ValueNotifier<int>(0);
  final ValueNotifier<int> _closeChapterSignal = ValueNotifier<int>(0);
  bool _isHelpOpen = false;

  @override
  void dispose() {
    _focusCaptureSignal.dispose();
    _closeChapterSignal.dispose();
    super.dispose();
  }

  Future<void> _openHelpScreen(AppSettings settings) async {
    if (_isHelpOpen || !mounted) {
      return;
    }
    _isHelpOpen = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => HelpGuideScreen(settings: settings),
        ),
      );
    } finally {
      _isHelpOpen = false;
    }
  }

  void _openChapterInReader(String chapterId, {required bool isDesktop}) {
    ref.read(vaultControllerProvider.notifier).selectChapter(chapterId);
    setState(() {
      if (isDesktop) {
        _desktopIndex = 0;
      } else {
        _mobileIndex = 3;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(vaultControllerProvider);
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= AdaptiveShell.desktopBreakpoint;
    final dueCount = state.dueReviewCardsOn(DateTime.now()).length;

    ref.listen<VaultUiState>(vaultControllerProvider, (prev, next) {
      if (next.statusBanner != null &&
          next.statusBanner != prev?.statusBanner &&
          context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(next.statusBanner!)),
        );
      }
    });

    if (state.isLoading && state.sources.isEmpty) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 12),
              Text('Инициализация локального хранилища AnchorRead...'),
            ],
          ),
        ),
      );
    }

    if (isDesktop) {
      return CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.digit1, alt: true): () =>
              setState(() => _desktopIndex = 0),
          const SingleActivator(LogicalKeyboardKey.digit2, alt: true): () =>
              setState(() => _desktopIndex = 1),
          const SingleActivator(LogicalKeyboardKey.digit3, alt: true): () =>
              setState(() => _desktopIndex = 2),
          const SingleActivator(LogicalKeyboardKey.digit4, alt: true): () =>
              setState(() => _desktopIndex = 3),
          const SingleActivator(LogicalKeyboardKey.digit5, alt: true): () =>
              setState(() => _desktopIndex = 4),
          const SingleActivator(
            LogicalKeyboardKey.keyR,
            control: true,
            shift: true,
          ): () => setState(() => _desktopIndex = 3),
          const SingleActivator(
            LogicalKeyboardKey.keyC,
            control: true,
            shift: true,
          ): () {
            setState(() => _desktopIndex = 0);
            _focusCaptureSignal.value++;
          },
          const SingleActivator(
            LogicalKeyboardKey.keyE,
            control: true,
            shift: true,
          ): () {
            setState(() => _desktopIndex = 0);
            _closeChapterSignal.value++;
          },
          const SingleActivator(LogicalKeyboardKey.f1): () =>
              _openHelpScreen(state.settings),
          const _ControlPhysicalSlashActivator(): () =>
              _openHelpScreen(state.settings),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  selectedIndex: _desktopIndex,
                  onDestinationSelected: (idx) =>
                      setState(() => _desktopIndex = idx),
                  labelType: NavigationRailLabelType.all,
                  leading: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      children: [
                        Icon(Icons.anchor, size: 26),
                        SizedBox(height: 4),
                        Text(
                          'AnchorRead',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  destinations: [
                    const NavigationRailDestination(
                      icon: Icon(Icons.menu_book_outlined),
                      selectedIcon: Icon(Icons.menu_book),
                      label: Text('Читалка'),
                    ),
                    NavigationRailDestination(
                      icon: Badge(
                        label: Text(
                          '${state.wipStatus.inboxCount}/${state.wipStatus.wipLimit}',
                        ),
                        backgroundColor: state.wipStatus.isLimitReached
                            ? Theme.of(context).colorScheme.secondary
                            : null,
                        child: const Icon(Icons.inbox_outlined),
                      ),
                      selectedIcon: const Icon(Icons.inbox),
                      label: const Text('Инбокс'),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.hub_outlined),
                      selectedIcon: Icon(Icons.hub),
                      label: Text('Абстракции'),
                    ),
                    NavigationRailDestination(
                      icon: Badge(
                        isLabelVisible: dueCount > 0,
                        label: Text('$dueCount'),
                        child: const Icon(Icons.replay_outlined),
                      ),
                      selectedIcon: const Icon(Icons.replay),
                      label: const Text('Повторение'),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.settings_outlined),
                      selectedIcon: Icon(Icons.settings),
                      label: Text('Хранилище'),
                    ),
                  ],
                  trailing: Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              key: const Key('nav_help_btn'),
                              tooltip: 'Инструкция (F1)',
                              icon: const Icon(Icons.help_outline),
                              onPressed: () => _openHelpScreen(state.settings),
                            ),
                            Text(
                              'Инструкция',
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  child: IndexedStack(
                    index: _desktopIndex,
                    children: [
                      ReaderWorkspaceScreen(
                        isDesktop: true,
                        onNavigateToInbox: () =>
                            setState(() => _desktopIndex = 1),
                        onOpenHelp: () => _openHelpScreen(state.settings),
                        focusCaptureSignal: _focusCaptureSignal,
                        triggerCloseChapterSignal: _closeChapterSignal,
                      ),
                      const InboxScreen(),
                      AbstractionsScreen(
                        isDesktop: true,
                        onOpenChapter: (id) =>
                            _openChapterInReader(id, isDesktop: true),
                      ),
                      const ReviewScreen(),
                      SettingsScreen(
                        onOpenHelp: () => _openHelpScreen(state.settings),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('AnchorRead'),
        actions: [
          IconButton(
            key: const Key('mobile_help_btn'),
            tooltip: 'Инструкция',
            icon: const Icon(Icons.help_outline),
            onPressed: () => _openHelpScreen(state.settings),
          ),
          IconButton(
            key: const Key('mobile_settings_btn'),
            tooltip: 'Настройки и хранилище',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text('Настройки и хранилище')),
                    body: SettingsScreen(
                      onOpenHelp: () => _openHelpScreen(state.settings),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: IndexedStack(
        index: _mobileIndex,
        children: [
          const ReviewScreen(),
          MobileCaptureScreen(
            onNavigateToReader: () => setState(() => _mobileIndex = 3),
          ),
          AbstractionsScreen(
            isDesktop: false,
            onOpenChapter: (id) => _openChapterInReader(id, isDesktop: false),
          ),
          ReaderWorkspaceScreen(
            isDesktop: false,
            onNavigateToInbox: () => setState(() => _mobileIndex = 2),
            onOpenHelp: () => _openHelpScreen(state.settings),
            focusCaptureSignal: _focusCaptureSignal,
            triggerCloseChapterSignal: _closeChapterSignal,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _mobileIndex,
        onDestinationSelected: (idx) => setState(() => _mobileIndex = idx),
        destinations: [
          NavigationDestination(
            icon: Badge(
              isLabelVisible: dueCount > 0,
              label: Text('$dueCount'),
              child: const Icon(Icons.replay_outlined),
            ),
            label: 'Повторение',
          ),
          const NavigationDestination(
            icon: Icon(Icons.bookmark_add_outlined),
            label: 'Захват',
          ),
          const NavigationDestination(
            icon: Icon(Icons.hub_outlined),
            label: 'Абстракции',
          ),
          const NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            label: 'Читалка',
          ),
        ],
      ),
    );
  }
}

/// Matches Ctrl+/ by either logical slash or physical slash so Windows users
/// on non-Latin keyboard layouts can still open Help cleanly.
class _ControlPhysicalSlashActivator extends ShortcutActivator {
  const _ControlPhysicalSlashActivator();

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) {
    if (event is! KeyDownEvent) {
      return false;
    }
    final isSlash = event.physicalKey == PhysicalKeyboardKey.slash ||
        event.logicalKey == LogicalKeyboardKey.slash;
    if (!isSlash) {
      return false;
    }
    final hasModifier = state.isControlPressed ||
        (!kIsWeb &&
            defaultTargetPlatform == TargetPlatform.macOS &&
            state.isMetaPressed);
    return hasModifier && !state.isAltPressed && !state.isShiftPressed;
  }

  @override
  String debugDescribeKeys() => 'Ctrl + /';
}
