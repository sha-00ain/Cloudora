/// Where a file can be sent.
enum ShareKind { person, group, savedMessages }

final class ShareTarget {
  const ShareTarget({
    required this.chatId,
    required this.title,
    required this.kind,
  });

  final int chatId;
  final String title;
  final ShareKind kind;
}

/// What happened to one [share] request.
final class ShareOutcome {
  const ShareOutcome({
    required this.files,
    required this.deliveredTo,
    required this.failedTo,
  });

  /// How many files were part of the request (folders expanded, trashed and
  /// missing files left out).
  final int files;

  /// Chats that received everything.
  final List<ShareTarget> deliveredTo;

  /// Chats where at least one batch failed.
  final List<ShareTarget> failedTo;

  bool get nothingToShare => files == 0;
  bool get allDelivered => failedTo.isEmpty && deliveredTo.isNotEmpty;
}
