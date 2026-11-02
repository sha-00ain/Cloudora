import 'dart:io';

import 'package:open_filex/open_filex.dart';

/// Opens a local file in the system's default app (Android chooser, Windows
/// file association). Returns false when no app can open it.
typedef ExternalOpener = Future<bool> Function(String path);

Future<bool> openWithSystem(String path) async {
  try {
    if (Platform.isWindows) {
      // The shell's own "open" verb: same as double-clicking in Explorer.
      final r = await Process.run('rundll32', [
        'url.dll,FileProtocolHandler',
        path,
      ]);
      return r.exitCode == 0;
    }
    final result = await OpenFilex.open(path);
    return result.type == ResultType.done;
  } on Object {
    return false;
  }
}
