import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Windows: the user's Downloads folder. Android: the app's own external
/// folder (no storage permission needed; reachable from a file manager on
/// older Android versions). Always inside a `Cloudora` sub-folder.
Future<String> defaultDownloadDirectory() async {
  Directory? base;
  if (Platform.isWindows) {
    base = await getDownloadsDirectory();
  } else if (Platform.isAndroid) {
    final external = await getExternalStorageDirectory();
    if (external != null) base = Directory(p.join(external.path, 'Downloads'));
  }
  base ??= await getApplicationDocumentsDirectory();
  final dir = Directory(p.join(base.path, 'Cloudora'));
  await dir.create(recursive: true);
  return dir.path;
}
