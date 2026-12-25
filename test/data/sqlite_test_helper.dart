import 'dart:ffi';
import 'dart:io';

import 'package:sqlite3/open.dart';

/// Configures SQLite dynamic library loading strictly for test environments.
void configureSqliteForTests() {
  if (Platform.isLinux) {
    open.overrideFor(OperatingSystem.linux, () {
      const candidates = ['libsqlite3.so', 'libsqlite3.so.0'];
      for (final candidate in candidates) {
        try {
          return DynamicLibrary.open(candidate);
        } on ArgumentError {
          // Try next system SQLite library path.
        }
      }
      return DynamicLibrary.open('libsqlite3.so');
    });
    return;
  }
  if (!Platform.isWindows) {
    return;
  }
  open.overrideFor(OperatingSystem.windows, () {
    try {
      return DynamicLibrary.open('sqlite3.dll');
    } on ArgumentError {
      final candidates = <String>[
        r'C:\Python313\DLLs\sqlite3.dll',
        if (Platform.environment['LOCALAPPDATA'] != null)
          '${Platform.environment['LOCALAPPDATA']}\\Programs\\Python\\Python313\\DLLs\\sqlite3.dll',
      ];
      for (final path in candidates) {
        if (File(path).existsSync()) {
          return DynamicLibrary.open(path);
        }
      }
      rethrow;
    }
  });
}
