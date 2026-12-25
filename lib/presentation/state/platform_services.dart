import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Platform abstraction for resolving default storage directory and picking
/// files/folders, enabling clean fakes in widget tests.
abstract interface class PlatformFileService {
  Future<String> getDefaultVaultPath();

  Future<String?> pickVaultDirectory();

  Future<({String name, String content})?> pickTextOrMarkdownFile();

  Future<String?> pickPdfFile();
}

/// Real desktop/mobile implementation backed by `path_provider` and `file_picker`.
class DevicePlatformFileService implements PlatformFileService {
  const DevicePlatformFileService();

  @override
  Future<String> getDefaultVaultPath() async {
    final docsDir = await getApplicationDocumentsDirectory();
    return p.join(docsDir.path, 'AnchorReadVault');
  }

  @override
  Future<String?> pickVaultDirectory() async {
    return FilePicker.getDirectoryPath(
      dialogTitle: 'Выберите папку для Markdown-хранилища AnchorRead',
    );
  }

  @override
  Future<({String name, String content})?> pickTextOrMarkdownFile() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['md', 'txt', 'markdown'],
      withData: false,
    );
    if (result == null || result.files.isEmpty) {
      return null;
    }
    final picked = result.files.first;
    final filePath = picked.path;
    if (filePath == null || filePath.isEmpty) {
      return null;
    }
    final content = await File(filePath).readAsString();
    return (name: picked.name, content: content);
  }

  @override
  Future<String?> pickPdfFile() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
      withData: false,
    );
    if (result == null || result.files.isEmpty) {
      return null;
    }
    return result.files.first.path;
  }
}
