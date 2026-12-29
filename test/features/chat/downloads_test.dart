import 'dart:io';

import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/chat/download_manager.dart';
import 'package:cloudora/features/chat/downloads_page.dart';
import 'package:cloudora/features/chat/folder_bar.dart';
import 'package:cloudora/integrations/telegram/tdlib_chat_gateway.dart';
import 'package:cloudora/integrations/telegram/tdlib_media_streamer.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';

Widget host(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

const _video = ChatAttachment(
  fileId: 9,
  name: 'clip.mp4',
  size: 1000,
  mime: 'video/mp4',
);

void main() {
  group('chat streaming', () {
    test(
      'serves ranges of a chat file by id and keeps the cached copy',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'cloudora_chat_stream',
        );
        addTearDown(() => dir.delete(recursive: true));
        final data = File('${dir.path}/v.bin')
          ..writeAsBytesSync(List.generate(1000, (i) => i % 251));
        final calls = <String>[];
        Future<Map<String, dynamic>> td(
          Map<String, dynamic> r, {
          Duration? timeout,
        }) async {
          calls.add(r['@type'] as String);
          if (r['@type'] == 'getFile') {
            return {
              'local': {
                'path': data.path,
                'is_downloading_completed': true,
                'download_offset': 0,
                'downloaded_prefix_size': 1000,
              },
            };
          }
          return {'@type': 'ok'};
        }

        HttpOverrides.global = null; // the widget binding would answer 400
        final stream = await TdlibMediaStreamer(
          td,
        ).openFileId(9, size: 1000, mime: 'video/mp4');
        final client = HttpClient();
        try {
          final req = await client.getUrl(Uri.parse(stream.url));
          req.headers.set(HttpHeaders.rangeHeader, 'bytes=100-109');
          final res = await req.close();
          expect(res.statusCode, 206);
          final body = await res.fold<List<int>>([], (a, b) => a..addAll(b));
          expect(body, data.readAsBytesSync().sublist(100, 110));
        } finally {
          client.close(force: true);
          await stream.close();
        }
        expect(calls, contains('cancelDownloadFile'));
        expect(calls, isNot(contains('deleteFile')));
      },
    );

    test('an unknown size cannot be streamed', () {
      expect(
        TdlibMediaStreamer(
          (r, {Duration? timeout}) async => {},
        ).openFileId(1, size: 0, mime: 'x'),
        throwsStateError,
      );
    });

    test(
      'the TDLib gateway reports progress and starts / cancels downloads',
      () async {
        final sent = <Map<String, dynamic>>[];
        final g = TdlibChatGateway(
          request: (r, {Duration? timeout}) async {
            sent.add(r);
            if (r['@type'] == 'getFile') {
              return {
                'size': 1000,
                'local': {
                  'downloaded_size': 250,
                  'is_downloading_completed': false,
                  'path': '/x',
                },
              };
            }
            return {'@type': 'ok'};
          },
          updates: const Stream.empty(),
          storageChatId: () async => null,
        );
        final pr = await g.fileProgress(9);
        expect(pr.downloaded, 250);
        expect(pr.total, 1000);
        expect(pr.done, isFalse);
        expect(pr.path, isNull);
        expect(pr.fraction, 0.25);
        await g.startDownload(9);
        expect(sent.last['@type'], 'downloadFile');
        expect(sent.last['synchronous'], isFalse);
        await g.cancelDownload(9);
        expect(sent.last['@type'], 'cancelDownloadFile');
      },
    );
  });

  group('DownloadManager', () {
    test('tracks progress to done, then saves a copy', () async {
      final dir = await Directory.systemTemp.createTemp('cloudora_dl');
      addTearDown(() => dir.delete(recursive: true));
      final cached = File('${dir.path}/cache.bin')..writeAsStringSync('hello');
      final out = Directory('${dir.path}/out');
      final g = FakeChatGateway();
      final m = DownloadManager(
        g,
        pollEvery: const Duration(milliseconds: 10),
        downloadsDir: () async => out,
      );
      addTearDown(m.dispose);

      await m.start(_video, MessageKind.video);
      expect(g.started, [9]);
      expect(m.activeCount, 1);

      g.progress[9] = const FileProgress(
        downloaded: 400,
        total: 1000,
        done: false,
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(m.items.single.downloaded, 400);

      g.progress[9] = FileProgress(
        downloaded: 1000,
        total: 1000,
        done: true,
        path: cached.path,
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(m.items.single.state, DownloadState.done);
      expect(m.activeCount, 0);

      final saved = await m.saveCopy(9);
      expect(saved, isNotNull);
      expect(File(saved!).readAsStringSync(), 'hello');
      expect(saved.endsWith('clip.mp4'), isTrue);
      expect(await m.saveCopy(9), isNot(saved), reason: 'never overwrites');
    });

    test(
      'cancel stops it; retry starts it again; a refused start is a failure',
      () async {
        final g = FakeChatGateway();
        final m = DownloadManager(
          g,
          pollEvery: const Duration(milliseconds: 10),
        );
        addTearDown(m.dispose);
        await m.start(_video, MessageKind.video);
        await m.cancel(9);
        expect(g.cancelled, [9]);
        expect(m.items.single.state, DownloadState.cancelled);
        await m.retry(9);
        expect(g.started, [9, 9]);
        expect(m.items.single.state, DownloadState.downloading);
        await m.cancel(9);

        g.failExtra = true;
        await m.start(
          const ChatAttachment(fileId: 3, name: 'b.bin', size: 5, mime: ''),
          MessageKind.document,
        );
        expect(m.items.first.state, DownloadState.failed);
      },
    );

    test('one shared manager per gateway', () {
      final g = FakeChatGateway();
      expect(identical(DownloadManager.of(g), DownloadManager.of(g)), isTrue);
    });

    testWidgets('the page lists items with progress and cancel', (
      tester,
    ) async {
      final g = FakeChatGateway();
      final m = DownloadManager(g, pollEvery: const Duration(hours: 1));
      addTearDown(m.dispose);
      await tester.pumpWidget(host(DownloadsPage(manager: m)));
      expect(find.byKey(const Key('downloads-empty')), findsOneWidget);

      await m.start(_video, MessageKind.video);
      await tester.pump();
      expect(find.text('clip.mp4'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      await tester.tap(find.byKey(const Key('download-cancel-9')));
      await tester.pump();
      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.byKey(const Key('download-retry-9')), findsOneWidget);
      await tester.tap(find.byKey(const Key('downloads-clear')));
      await tester.pump();
      expect(find.byKey(const Key('downloads-empty')), findsOneWidget);
    });
  });

  group('FolderBar', () {
    final folders = [
      for (var i = 1; i <= 12; i++)
        ChatFolder(id: i, title: 'Folder number $i'),
    ];

    testWidgets('mouse wheel scrolls sideways and the arrows appear', (
      tester,
    ) async {
      int? picked = -1;
      await tester.pumpWidget(
        host(
          Scaffold(
            body: FolderBar(
              allLabel: 'All',
              folders: folders,
              selectedId: null,
              onSelect: (id) => picked = id,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('folders-left')), findsNothing);
      expect(find.byKey(const Key('folders-right')), findsOneWidget);

      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        pointer.hover(tester.getCenter(find.byKey(const Key('chat-folders')))),
      );
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 300)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('folders-left')), findsOneWidget);

      // 300 px in, each press moves 240 px: two presses reach the start.
      await tester.tap(find.byKey(const Key('folders-left')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('folders-left')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('folders-left')), findsNothing);
      await tester.tap(find.byKey(const Key('folder-all')));
      expect(picked, isNull);
    });

    testWidgets('a short list shows no arrows', (tester) async {
      await tester.pumpWidget(
        host(
          Scaffold(
            body: FolderBar(
              allLabel: 'All',
              folders: folders.take(2).toList(),
              selectedId: 1,
              onSelect: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('folders-left')), findsNothing);
      expect(find.byKey(const Key('folders-right')), findsNothing);
    });
  });
}
