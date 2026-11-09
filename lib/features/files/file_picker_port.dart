import 'package:file_picker/file_picker.dart';

/// Chooses local files to upload. A port so tests need no native dialog.
abstract interface class FilePickerPort {
  /// Absolute paths of the chosen files; empty when the user cancels.
  Future<List<String>> pickFiles();

  /// One image (profile photo); `null` when the user cancels.
  Future<String?> pickImage();
}

/// Native picker (Android document picker, Windows file dialog).
///
/// `withData: false` keeps the bytes out of memory. On Android the plugin
/// copies the chosen file into the app cache and returns that path, so a very
/// large upload briefly needs the same amount of free space.
class PlatformFilePicker implements FilePickerPort {
  const PlatformFilePicker();

  @override
  Future<List<String>> pickFiles() async {
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      withData: false,
    );
    if (result == null) return const [];
    return result.paths.whereType<String>().toList(growable: false);
  }

  @override
  Future<String?> pickImage() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: false,
    );
    return result?.paths.whereType<String>().firstOrNull;
  }
}
