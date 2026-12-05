import 'dart:async';

/// Error object returned by TDLib (`error` type). Messages here come from
/// Telegram and never contain user secrets.
final class TdError implements Exception {
  const TdError(this.code, this.message);

  final int code;
  final String message;

  @override
  String toString() => 'TdError($code, $message)';
}

/// Low-level JSON transport to one TDLib client instance.
///
/// Implementations: [TdFfiTransport] (real, via libtdjson) and fakes in tests.
/// Only the Telegram integration layer may use this; the UI never does.
abstract interface class TdTransport {
  /// Unsolicited updates (`update*` objects), as decoded JSON.
  Stream<Map<String, dynamic>> get updates;

  /// Sends a request and completes with its response object.
  /// Throws [TdError] when TDLib answers with an error, or
  /// [TimeoutException] when no answer arrives in [timeout].
  Future<Map<String, dynamic>> send(
    Map<String, dynamic> request, {
    Duration timeout = const Duration(seconds: 30),
  });

  /// Releases isolates and ports. Does not log out.
  Future<void> close();
}

/// Creates a fresh transport (one TDLib client). A new one is needed after
/// TDLib reports `authorizationStateClosed`.
typedef TdTransportFactory = Future<TdTransport> Function();

/// Sends one request to the signed-in TDLib client and returns the response.
/// Throws [TdError] when TDLib answers with an error.
typedef TdRequest =
    Future<Map<String, dynamic>> Function(Map<String, dynamic> request);

/// Like [TdRequest] with a custom time limit, for requests that legitimately
/// take long (a synchronous file download).
typedef TdLongRequest =
    Future<Map<String, dynamic>> Function(
      Map<String, dynamic> request, {
      Duration timeout,
    });
