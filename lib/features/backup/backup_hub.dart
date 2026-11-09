import 'package:flutter/foundation.dart';

import '../files/files_controller.dart';
import 'backup_runner.dart';

/// Lets screens outside the Drive tab (Settings, Gallery) reach the backup
/// runner and the Drive controller, which the Drive tab creates once it is
/// ready.
class BackupHub extends ValueNotifier<BackupRunner?> {
  BackupHub() : super(null);

  /// The Drive controller (for the Gallery's cloud items), once ready.
  final ValueNotifier<FilesController?> drive = ValueNotifier(null);
}
