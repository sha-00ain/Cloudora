import 'package:open_filex/open_filex.dart';

/// Opens a local file in the system's default app (Android chooser, Windows
/// file association). Returns false when no app can open it.
typedef ExternalOpener = Future<bool> Function(String path);

Future<bool> openWithSystem(String path) async {
  try {
    final result = await OpenFilex.open(path);
    return result.type == ResultType.done;
  } on Object {
    return false;
  }
}
