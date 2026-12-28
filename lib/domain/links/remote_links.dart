import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

/// The two global links of the Aethryon Labs ecosystem: Get In Touch and
/// Support. They are managed centrally (AUS "Central Links", `GET /v1/links`,
/// see docs/CENTRAL_LINKS.md) so they can change without an app release.
@immutable
class LinkSet {
  const LinkSet({required this.getInTouchUrl, required this.supportUrl});

  /// Compiled-in last resort when nothing valid was ever received.
  static final LinkSet defaults = LinkSet(
    getInTouchUrl: Uri.parse('https://aethryon-labs.sh010.workers.dev/'),
    supportUrl: Uri.parse('https://aethryon-labs.sh010.workers.dev/support/'),
  );

  final Uri getInTouchUrl;
  final Uri supportUrl;

  @override
  bool operator ==(Object other) =>
      other is LinkSet &&
      other.getInTouchUrl == getInTouchUrl &&
      other.supportUrl == supportUrl;

  @override
  int get hashCode => Object.hash(getInTouchUrl, supportUrl);
}

/// A document accepted from the server (or the cache).
@immutable
class LinksDocument {
  const LinksDocument({
    required this.configVersion,
    required this.links,
    this.etag,
  });

  final int configVersion;
  final LinkSet links;
  final String? etag;
}

/// Accepts only https URLs without credentials and with a public-looking host.
Uri? validLinkUrl(Object? raw) {
  if (raw is! String || raw.length > 2048) return null;
  final Uri uri;
  try {
    uri = Uri.parse(raw.trim());
  } on FormatException {
    return null;
  }
  if (uri.scheme != 'https' || !uri.hasAuthority) return null;
  if (uri.userInfo.isNotEmpty) return null;
  final host = uri.host.toLowerCase();
  if (host.isEmpty || !host.contains('.') || host == 'localhost') return null;
  if (host.endsWith('.local') || host.endsWith('.internal')) return null;
  // Literal IP addresses: only public ones.
  final ip = RegExp(
    r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$',
  ).firstMatch(host);
  if (ip != null) {
    final a = int.parse(ip.group(1)!);
    final b = int.parse(ip.group(2)!);
    if (a == 10 || a == 127 || a == 0 || (a == 169 && b == 254)) return null;
    if (a == 172 && b >= 16 && b <= 31) return null;
    if (a == 192 && b == 168) return null;
  }
  if (host.contains(':') || host.startsWith('[')) return null;
  return uri;
}

/// Parses a `/v1/links` body. Returns null for anything invalid: wrong
/// schema, bad version, oversize or a URL that does not validate. Unknown
/// extra fields are ignored so the schema can grow.
LinksDocument? parseLinksDocument(String body, {String? etag}) {
  if (body.length > 8 * 1024) return null;
  final Object? json;
  try {
    json = jsonDecode(body);
  } on FormatException {
    return null;
  }
  if (json is! Map) return null;
  if (json['schema_version'] != 1) return null;
  final version = json['config_version'];
  if (version is! int || version < 1) return null;
  final links = json['links'];
  if (links is! Map) return null;
  final touch = validLinkUrl(links['get_in_touch_url']);
  final support = validLinkUrl(links['support_url']);
  if (touch == null || support == null) return null;
  return LinksDocument(
    configVersion: version,
    links: LinkSet(getInTouchUrl: touch, supportUrl: support),
    etag: etag,
  );
}

/// Keeps the last valid document across restarts.
abstract interface class LinksStore {
  Future<String?> read();
  Future<void> write(String value);
}

class LinksFetchResult {
  const LinksFetchResult.ok(this.body, this.etag) : notModified = false;
  const LinksFetchResult.notModified()
    : body = null,
      etag = null,
      notModified = true;

  final String? body;
  final String? etag;
  final bool notModified;
}

/// Gets the published document. Throws on any network or HTTP problem.
abstract interface class LinksFetcher {
  Future<LinksFetchResult> fetch({String? etag});
}

/// The single source of the Get In Touch and Support URLs. Every screen reads
/// from here at the moment the user taps a button.
class LinksService extends ChangeNotifier {
  LinksService({
    LinksStore? store,
    LinksFetcher? fetcher,
    DateTime Function()? clock,
    this.minRefreshInterval = const Duration(hours: 6),
  }) : _store = store,
       _fetcher = fetcher,
       _clock = clock ?? DateTime.now;

  final LinksStore? _store;
  final LinksFetcher? _fetcher;
  final DateTime Function() _clock;
  final Duration minRefreshInterval;

  LinksDocument? _doc;
  DateTime? _lastTry;
  bool _busy = false;

  LinkSet get current => _doc?.links ?? LinkSet.defaults;
  Uri get getInTouchUrl => current.getInTouchUrl;
  Uri get supportUrl => current.supportUrl;
  int get configVersion => _doc?.configVersion ?? 0;

  /// Loads the cached document. Never throws: a corrupt cache is "no cache".
  Future<void> load() async {
    try {
      final text = await _store?.read();
      if (text == null) return;
      final map = jsonDecode(text);
      if (map is! Map) return;
      final doc = parseLinksDocument(
        map['body'] is String ? map['body'] as String : '',
        etag: map['etag'] is String ? map['etag'] as String : null,
      );
      if (doc == null) return;
      _doc = doc;
      notifyListeners();
    } on Object {
      // Treated as no cache.
    }
  }

  /// Asks the server for a newer document, at most once per
  /// [minRefreshInterval] unless [force]. Never throws, never blocks the UI.
  Future<void> refresh({bool force = false}) async {
    final fetcher = _fetcher;
    if (fetcher == null || _busy) return;
    final now = _clock();
    final last = _lastTry;
    if (!force && last != null && now.difference(last) < minRefreshInterval) {
      return;
    }
    _busy = true;
    _lastTry = now;
    try {
      final res = await fetcher.fetch(etag: _doc?.etag);
      if (res.notModified) return;
      final body = res.body;
      if (body == null) return;
      final doc = parseLinksDocument(body, etag: res.etag);
      if (doc == null) return;
      if (doc.configVersion < configVersion) return;
      final changed = doc.links != current;
      _doc = doc;
      await _store?.write(
        jsonEncode(<String, Object?>{'body': body, 'etag': res.etag}),
      );
      if (changed) notifyListeners();
    } on Object {
      // Offline, timeout, 5xx...: keep what we have.
    } finally {
      _busy = false;
    }
  }
}
