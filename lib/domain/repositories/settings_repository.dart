/// User settings persisted outside the knowledge Markdown files.
class AppSettings {
  const AppSettings({
    this.vaultPath,
    this.inboxWipLimit = 7,
    this.copyPasteThreshold = 0.45,
    this.isDarkTheme = false,
  });

  final String? vaultPath;
  final int inboxWipLimit;
  final double copyPasteThreshold;
  final bool isDarkTheme;

  AppSettings copyWith({
    String? vaultPath,
    bool clearVaultPath = false,
    int? inboxWipLimit,
    double? copyPasteThreshold,
    bool? isDarkTheme,
  }) {
    return AppSettings(
      vaultPath: clearVaultPath ? null : (vaultPath ?? this.vaultPath),
      inboxWipLimit: inboxWipLimit ?? this.inboxWipLimit,
      copyPasteThreshold: copyPasteThreshold ?? this.copyPasteThreshold,
      isDarkTheme: isDarkTheme ?? this.isDarkTheme,
    );
  }
}

/// Persistence contract for application configuration.
abstract interface class SettingsRepository {
  Future<AppSettings> load();

  Future<void> save(AppSettings settings);
}
