import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

/// Opens the local SQLite database using the platform `sqlite3` library
/// (`sqlite3_flutter_libs` at app runtime, or test overrides in `test/`).
class SqliteLibraryLoader {
  const SqliteLibraryLoader._();

  static bool _androidWorkaroundPrepared = false;

  static Future<void> prepareForCurrentPlatform() async {
    if (_androidWorkaroundPrepared) {
      return;
    }
    _androidWorkaroundPrepared = true;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
      } on MissingPluginException {
        // Ignore in headless/widget tests without platform method channels.
      }
    }
  }

  static Database openFile(String path) {
    return sqlite3.open(path);
  }

  static Database openInMemory() {
    return sqlite3.openInMemory();
  }
}
