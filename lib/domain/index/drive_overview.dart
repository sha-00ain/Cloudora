import 'file_query.dart';
import 'index_models.dart';

/// Numbers shown on the Drive home screen.
final class DriveOverview {
  const DriveOverview({
    required this.totalFiles,
    required this.totalBytes,
    required this.counts,
    required this.recent,
  });

  static const empty = DriveOverview(
    totalFiles: 0,
    totalBytes: 0,
    counts: {},
    recent: [],
  );

  final int totalFiles;
  final int totalBytes;
  final Map<SmartCollection, int> counts;
  final List<FileRecord> recent;

  int countOf(SmartCollection c) => counts[c] ?? 0;
}
