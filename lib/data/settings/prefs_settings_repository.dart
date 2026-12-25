import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/repositories/settings_repository.dart';

/// Persists non-knowledge user preferences via `SharedPreferences`.
class PrefsSettingsRepository implements SettingsRepository {
  PrefsSettingsRepository(this._prefsFuture);

  final Future<SharedPreferences> _prefsFuture;

  static const _keyVaultPath = 'anchor_read.vault_path';
  static const _keyWipLimit = 'anchor_read.inbox_wip_limit';
  static const _keyCopyThreshold = 'anchor_read.copy_paste_threshold';
  static const _keyDarkTheme = 'anchor_read.is_dark_theme';

  @override
  Future<AppSettings> load() async {
    final prefs = await _prefsFuture;
    return AppSettings(
      vaultPath: prefs.getString(_keyVaultPath),
      inboxWipLimit: prefs.getInt(_keyWipLimit) ?? 7,
      copyPasteThreshold: prefs.getDouble(_keyCopyThreshold) ?? 0.45,
      isDarkTheme: prefs.getBool(_keyDarkTheme) ?? false,
    );
  }

  @override
  Future<void> save(AppSettings settings) async {
    final prefs = await _prefsFuture;
    if (settings.vaultPath == null || settings.vaultPath!.isEmpty) {
      await prefs.remove(_keyVaultPath);
    } else {
      await prefs.setString(_keyVaultPath, settings.vaultPath!);
    }
    await prefs.setInt(_keyWipLimit, settings.inboxWipLimit);
    await prefs.setDouble(_keyCopyThreshold, settings.copyPasteThreshold);
    await prefs.setBool(_keyDarkTheme, settings.isDarkTheme);
  }
}
