import 'dart:typed_data';

import 'call_models.dart';

/// Telegram's call signalling (TDLib). The audio itself is the media engine's
/// job (lib/data/io/call_engine.dart).
abstract interface class CallGateway {
  Stream<CallEvent> get events;

  /// Starts a call to [userId]; returns the call id.
  Future<int> create(
    int userId,
    CallProtocolInfo protocol, {
    bool video = false,
  });

  Future<void> accept(int callId, CallProtocolInfo protocol);

  /// Declines, cancels or ends. [duration] is in seconds.
  Future<void> discard(
    int callId, {
    required bool disconnected,
    required int duration,
  });

  Future<void> sendSignaling(int callId, Uint8List data);

  /// A display name for [userId] ("" if unknown).
  Future<String> userName(int userId);
}
