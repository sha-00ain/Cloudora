import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/feedback/feedback_models.dart';

/// `POST <base>/v1/feedback` (AUS). 202 = sent, 429 = too many.
class HttpFeedbackSender implements FeedbackSender {
  HttpFeedbackSender({
    required this.baseUrl,
    required this.source,
    this.timeout = const Duration(seconds: 15),
  });

  final String baseUrl;

  /// The app id, for example `com.cloudora.app`.
  final String source;
  final Duration timeout;

  @override
  Future<FeedbackOutcome> send(FeedbackReport report) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final base = baseUrl.endsWith('/')
          ? baseUrl.substring(0, baseUrl.length - 1)
          : baseUrl;
      final req = await client
          .postUrl(Uri.parse('$base/v1/feedback'))
          .timeout(timeout);
      req.headers.contentType = ContentType.json;
      final contact = report.contact?.trim();
      req.add(
        utf8.encode(
          jsonEncode(<String, Object?>{
            'source': source,
            'message': report.message.trim(),
            'category': report.category.name,
            if (contact != null && contact.isNotEmpty) 'contact': contact,
            'appVersion': report.appVersion,
            'platform': report.platform,
            'website': '',
          }),
        ),
      );
      final res = await req.close().timeout(timeout);
      await res.drain<void>().timeout(timeout);
      if (res.statusCode == 202 || res.statusCode == 200) {
        return FeedbackOutcome.sent;
      }
      if (res.statusCode == 429) return FeedbackOutcome.rateLimited;
      return FeedbackOutcome.failed;
    } on Object {
      return FeedbackOutcome.failed;
    } finally {
      client.close(force: true);
    }
  }
}
