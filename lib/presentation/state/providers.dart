import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/pdf/pdf_font_fallback_resolver.dart';
import '../../data/pdf/pdfrx_document_service.dart';
import '../../data/settings/prefs_settings_repository.dart';
import '../../domain/repositories/pdf_document_service.dart';
import '../../domain/repositories/settings_repository.dart';
import 'platform_services.dart';
import 'vault_controller.dart';
import 'vault_state.dart';

typedef PdfViewerWidgetBuilder = Widget Function(
  BuildContext context,
  String filePath,
  PdfViewerController controller,
  PdfViewerParams params,
  int initialPageNumber,
);

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return PrefsSettingsRepository(SharedPreferences.getInstance());
});

final platformFileServiceProvider = Provider<PlatformFileService>((ref) {
  return const DevicePlatformFileService();
});

final pdfDocumentServiceProvider = Provider<PdfDocumentService>((ref) {
  return const PdfrxDocumentService();
});

/// Optional builder override so widget tests can replace native `PdfViewer.file`.
final pdfViewerFactoryProvider = Provider<PdfViewerWidgetBuilder?>((ref) => null);

/// Shared platform + fallback [PdfFontManager] for native `PdfViewer.file`.
/// Returns `null` when [pdfViewerFactoryProvider] is overridden in tests.
final pdfFontManagerProvider = Provider<PdfFontManager?>((ref) {
  if (ref.watch(pdfViewerFactoryProvider) != null) {
    return null;
  }
  return AppPdfFontManager.instance.fontManager;
});

final vaultControllerProvider =
    StateNotifierProvider<VaultController, VaultUiState>((ref) {
  final controller = VaultController(
    settingsRepository: ref.watch(settingsRepositoryProvider),
    fileService: ref.watch(platformFileServiceProvider),
    pdfService: ref.watch(pdfDocumentServiceProvider),
  );
  controller.initialize();
  return controller;
});
