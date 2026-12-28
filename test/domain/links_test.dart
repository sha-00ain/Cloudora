import 'dart:convert';

import 'package:cloudora/domain/links/remote_links.dart';
import 'package:flutter_test/flutter_test.dart';

String doc({
  int version = 2,
  String touch = 'https://example.org/hello',
  String support = 'https://example.org/help',
  int schema = 1,
}) => jsonEncode({
  'schema_version': schema,
  'config_version': version,
  'links': {'get_in_touch_url': touch, 'support_url': support},
  'updated_at': '2026-11-24T10:00:00Z',
  'future_field': true,
});

class MemStore implements LinksStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
}

class FakeFetcher implements LinksFetcher {
  Object? next;
  String? lastEtag;
  int calls = 0;
  @override
  Future<LinksFetchResult> fetch({String? etag}) async {
    calls++;
    lastEtag = etag;
    final n = next;
    if (n is LinksFetchResult) return n;
    throw n ?? StateError('offline');
  }
}

void main() {
  group('validation', () {
    test('only public https URLs', () {
      expect(validLinkUrl('https://example.org/x'), isNotNull);
      for (final bad in [
        'http://example.org',
        'javascript:alert(1)',
        'file:///etc/passwd',
        'https://user:pw@example.org',
        'https://localhost/x',
        'https://192.168.1.1/x',
        'https://10.0.0.1/',
        'https://127.0.0.1/',
        'not a url',
        '',
        null,
        42,
      ]) {
        expect(validLinkUrl(bad), isNull, reason: '$bad');
      }
    });

    test('a document needs schema 1, version >= 1 and two valid links', () {
      expect(parseLinksDocument(doc()), isNotNull);
      expect(parseLinksDocument(doc(schema: 2)), isNull);
      expect(parseLinksDocument(doc(version: 0)), isNull);
      expect(parseLinksDocument(doc(touch: 'http://example.org')), isNull);
      expect(parseLinksDocument('{'), isNull);
      expect(parseLinksDocument('x' * 9000), isNull);
    });
  });

  group('LinksService', () {
    test('defaults when nothing was ever received', () {
      final s = LinksService();
      expect(
        s.getInTouchUrl.toString(),
        'https://aethryon-labs.sh010.workers.dev/',
      );
      expect(
        s.supportUrl.toString(),
        'https://aethryon-labs.sh010.workers.dev/support/',
      );
    });

    test('a remote document updates both links and is cached', () async {
      final store = MemStore();
      final fetcher = FakeFetcher()
        ..next = LinksFetchResult.ok(doc(), '"links-v2"');
      final s = LinksService(store: store, fetcher: fetcher);
      var notified = 0;
      s.addListener(() => notified++);
      await s.refresh();
      expect(s.getInTouchUrl.toString(), 'https://example.org/hello');
      expect(s.supportUrl.toString(), 'https://example.org/help');
      expect(s.configVersion, 2);
      expect(notified, 1);
      expect(store.value, isNotNull);
    });

    test('invalid remote values never replace a valid configuration', () async {
      final fetcher = FakeFetcher()..next = LinksFetchResult.ok(doc(), '"v2"');
      final s = LinksService(
        fetcher: fetcher,
        minRefreshInterval: Duration.zero,
      );
      await s.refresh();
      for (final bad in [
        doc(version: 3, touch: 'http://evil.example'),
        doc(version: 3, support: 'javascript:1'),
        doc(version: 1), // lower than stored
        'not json',
      ]) {
        fetcher.next = LinksFetchResult.ok(bad, null);
        await s.refresh();
        expect(s.supportUrl.toString(), 'https://example.org/help');
      }
      fetcher.next = StateError('500');
      await s.refresh();
      expect(s.supportUrl.toString(), 'https://example.org/help');
    });

    test('the cached copy works offline after a restart', () async {
      final store = MemStore();
      final fetcher = FakeFetcher()..next = LinksFetchResult.ok(doc(), '"v2"');
      await LinksService(store: store, fetcher: fetcher).refresh();

      final offline = LinksService(store: store, fetcher: FakeFetcher());
      await offline.load();
      await offline.refresh();
      expect(offline.supportUrl.toString(), 'https://example.org/help');
    });

    test('a corrupt cache is treated as no cache', () async {
      final store = MemStore()..value = '{{{';
      final s = LinksService(store: store);
      await s.load();
      expect(s.supportUrl, LinkSet.defaults.supportUrl);
    });

    test(
      'refreshes at most every 6 hours, sends the ETag, 304 keeps links',
      () async {
        var now = DateTime(2026, 12);
        final fetcher = FakeFetcher()
          ..next = LinksFetchResult.ok(doc(), '"v2"');
        final s = LinksService(fetcher: fetcher, clock: () => now);
        await s.refresh();
        await s.refresh();
        expect(fetcher.calls, 1);
        now = now.add(const Duration(hours: 6));
        fetcher.next = const LinksFetchResult.notModified();
        await s.refresh();
        expect(fetcher.calls, 2);
        expect(fetcher.lastEtag, '"v2"');
        expect(s.supportUrl.toString(), 'https://example.org/help');
      },
    );
  });
}
