import 'dart:io';

import '../../domain/accounts/accounts_controller.dart';

/// [AccountStore] in a single JSON file. Writes go through a temporary file
/// so a crash cannot leave half a document.
final class FileAccountStore implements AccountStore {
  FileAccountStore(this.path);

  final String path;

  @override
  Future<String?> read() async {
    final f = File(path);
    return await f.exists() ? f.readAsString() : null;
  }

  @override
  Future<void> write(String json) async {
    final f = File(path);
    await f.parent.create(recursive: true);
    final tmp = File('$path.tmp');
    await tmp.writeAsString(json, flush: true);
    await tmp.rename(path);
  }
}
