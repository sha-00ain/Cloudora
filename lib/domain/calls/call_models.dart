import 'dart:typed_data';

/// Where a call is, from the person's point of view.
enum CallPhase {
  /// We called; the other side has not answered yet.
  ringingOut,

  /// Somebody is calling us.
  ringingIn,

  /// Accepted; keys are being exchanged / the media path is being set up.
  connecting,

  /// Audio is flowing.
  active,

  /// The call is over (hung up, declined, missed, failed).
  ended,
}

enum CallEnd { hungUp, declined, missed, busy, failed, disconnected }

/// One Telegram call server (TDLib `callServer`).
final class CallServer {
  const CallServer({
    required this.id,
    required this.ipv4,
    required this.ipv6,
    required this.port,
    this.peerTag,
    this.username = '',
    this.password = '',
    this.supportsTurn = false,
    this.supportsStun = false,
  });

  final int id;
  final String ipv4;
  final String ipv6;
  final int port;

  /// Base64 16-byte tag of a Telegram reflector; null for WebRTC servers.
  final String? peerTag;
  final String username;
  final String password;
  final bool supportsTurn;
  final bool supportsStun;

  bool get isReflector => peerTag != null;
}

/// The data TDLib hands over when a call is ready (`callStateReady`).
final class CallReady {
  const CallReady({
    required this.minLayer,
    required this.maxLayer,
    required this.versions,
    required this.servers,
    required this.config,
    required this.encryptionKey,
    required this.allowP2p,
    required this.customParameters,
    required this.emojis,
  });

  final int minLayer;
  final int maxLayer;
  final List<String> versions;
  final List<CallServer> servers;

  /// JSON text with timeouts etc. (`call_connect_timeout_ms`, ...).
  final String config;

  /// 256 bytes, shared secret of the call.
  final Uint8List encryptionKey;
  final bool allowP2p;
  final String customParameters;

  /// The four emoji both people compare to be sure nobody is in the middle.
  final List<String> emojis;
}

final class CallInfo {
  const CallInfo({
    required this.id,
    required this.userId,
    required this.isOutgoing,
    required this.phase,
    this.isVideo = false,
    this.ready,
    this.end,
    this.error,
  });

  final int id;
  final int userId;
  final bool isOutgoing;
  final bool isVideo;
  final CallPhase phase;
  final CallReady? ready;
  final CallEnd? end;
  final String? error;
}

sealed class CallEvent {
  const CallEvent();
}

final class CallUpdated extends CallEvent {
  const CallUpdated(this.call);
  final CallInfo call;
}

/// Signalling bytes from the other side, to be handed to the media engine.
final class CallSignaling extends CallEvent {
  const CallSignaling(this.callId, this.data);
  final int callId;
  final Uint8List data;
}

/// Supported protocol of the local media engine, sent to Telegram when a call
/// starts or is accepted.
final class CallProtocolInfo {
  const CallProtocolInfo({required this.maxLayer, required this.versions});
  final int maxLayer;
  final List<String> versions;
}
