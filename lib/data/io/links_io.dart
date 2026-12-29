import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/links/remote_links.dart';

/// The cached links document in one small JSON file.
class FileLinksStore implements LinksStore {
  FileLinksStore(this.path);
  final String path;

  @override
  Future<String?> read() async {
    try {
      return await File(path).readAsString();
    } on Object {
      return null;
    }
  }

  @override
  Future<void> write(String value) async {
    try {
      final file = File(path);
      await file.parent.create(recursive: true);
      final tmp = File('$path.tmp');
      await tmp.writeAsString(value, flush: true);
      await tmp.rename(path);
    } on Object {
      // The cache is a convenience.
    }
  }
}

/// `GET <base>/v1/links` with `If-None-Match`. Carries no identifier of the user.
class HttpLinksFetcher implements LinksFetcher {
  HttpLinksFetcher(this.baseUrl, {this.timeout = const Duration(seconds: 10)});
  final String baseUrl;
  final Duration timeout;

  @override
  Future<LinksFetchResult> fetch({String? etag}) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final base = baseUrl.endsWith('/')
          ? baseUrl.substring(0, baseUrl.length - 1)
          : baseUrl;
      final req = await client
          .getUrl(Uri.parse('$base/v1/links'))
          .timeout(timeout);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (etag != null) req.headers.set(HttpHeaders.ifNoneMatchHeader, etag);
      final res = await req.close().timeout(timeout);
      if (res.statusCode == 304) return const LinksFetchResult.notModified();
      if (res.statusCode != 200) {
        throw HttpException('status ${res.statusCode}');
      }
      final bytes = <int>[];
      await for (final chunk in res.timeout(timeout)) {
        bytes.addAll(chunk);
        if (bytes.length > 8 * 1024) throw const HttpException('too large');
      }
      return LinksFetchResult.ok(
        utf8.decode(bytes),
        res.headers.value(HttpHeaders.etagHeader),
      );
    } finally {
      client.close(force: true);
    }
  }
}
