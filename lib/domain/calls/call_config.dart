import 'dart:convert';

import 'call_models.dart';

/// Parses "2.4.4" style versions for ordering; unknown parts count as 0.
List<int> _parts(String v) => [
  for (final p in v.split('.')) int.tryParse(p) ?? 0,
];

int _compare(String a, String b) {
  final x = _parts(a);
  final y = _parts(b);
  for (var i = 0; i < 4; i++) {
    final l = i < x.length ? x[i] : 0;
    final r = i < y.length ? y[i] : 0;
    if (l != r) return l.compareTo(r);
  }
  return 0;
}

/// The newest protocol version both sides know, or null when none is shared.
String? pickVersion(List<String> remote, List<String> local) {
  final shared = [
    for (final v in remote)
      if (local.contains(v)) v,
  ];
  if (shared.isEmpty) return null;
  shared.sort(_compare);
  return shared.last;
}

/// The JSON configuration `cc_start` expects (see native/calls/cloudora_calls.cpp).
/// Returns null when the two sides share no protocol version.
Map<String, dynamic>? buildEngineConfig(
  CallReady ready, {
  required bool outgoing,
  required List<String> localVersions,
  required int localMaxLayer,
  bool video = false,
}) {
  final version = pickVersion(ready.versions, localVersions);
  if (version == null) return null;
  double seconds(String key, double fallback) {
    try {
      final decoded = jsonDecode(ready.config);
      final v = decoded is Map ? decoded[key] : null;
      return v is num && v > 0 ? v / 1000.0 : fallback;
    } on FormatException {
      return fallback;
    }
  }

  final endpoints = <Map<String, dynamic>>[];
  final rtcServers = <Map<String, dynamic>>[];
  for (final s in ready.servers) {
    if (s.isReflector) {
      endpoints.add({
        'id': s.id,
        'ipv4': s.ipv4,
        'ipv6': s.ipv6,
        'port': s.port,
        'peerTag': s.peerTag,
      });
    } else {
      for (final host in [s.ipv4, s.ipv6]) {
        if (host.isEmpty) continue;
        if (s.supportsStun) {
          rtcServers.add({
            'id': s.id,
            'host': host,
            'port': s.port,
            'login': '',
            'password': '',
            'turn': false,
          });
        }
        if (s.supportsTurn) {
          rtcServers.add({
            'id': s.id,
            'host': host,
            'port': s.port,
            'login': s.username,
            'password': s.password,
            'turn': true,
          });
        }
      }
    }
  }
  return <String, dynamic>{
    'version': version,
    'outgoing': outgoing,
    'video': video,
    'key': base64.encode(ready.encryptionKey),
    'allowP2p': ready.allowP2p,
    'maxLayer': ready.maxLayer < localMaxLayer ? ready.maxLayer : localMaxLayer,
    'initTimeout': seconds('call_connect_timeout_ms', 30),
    'receiveTimeout': seconds('call_packet_timeout_ms', 20),
    'customParameters': ready.customParameters,
    'endpoints': endpoints,
    'rtcServers': rtcServers,
  };
}
