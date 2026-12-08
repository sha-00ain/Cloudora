enum FeedbackCategory { general, bug, idea, praise, other }

enum FeedbackOutcome { sent, rateLimited, failed }

/// What is sent: the text, an optional contact and the app version. Nothing
/// that identifies the device or the person (no device id, IP or account).
class FeedbackReport {
  const FeedbackReport({
    required this.message,
    required this.category,
    required this.appVersion,
    required this.platform,
    this.contact,
  });

  final String message;
  final FeedbackCategory category;
  final String appVersion;
  final String platform;
  final String? contact;
}

abstract interface class FeedbackSender {
  /// Never throws.
  Future<FeedbackOutcome> send(FeedbackReport report);
}
