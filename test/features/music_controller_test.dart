import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/domain/media/playlist_queue.dart';
import 'package:cloudora/features/files/files_controller.dart';
import 'package:cloudora/features/files/music_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/files_fixture.dart';
import '../support/index_harness.dart';
import '../support/transfer_fakes.dart';

void main() {
  late FilesFixture fx;
  late FilesController c;
  late List<FileRecord> tracks;

  setUp(() async {
    fx = FilesFixture(chat: IndexHarness.chatId);
    c = FilesController(services: fx.services, picker: fx.picker);
    await c.start();
    tracks = [
      await fx.h.addFile('one.mp3', message: 1, mime: 'audio/mpeg'),
      await fx.h.addFile('two.mp3', message: 2, mime: 'audio/mpeg'),
    ];
  });

  tearDown(() async {
    c.dispose();
    await fx.dispose();
  });

  MusicController make() =>
      MusicController(tracks: tracks, open: c.openPreview);

  test(
    'start opens the first track; next opens the second and releases the first',
    () async {
      final m = make();
      final started = m.start();
      await fx.backend.waitForDownloads(1);
      fx.backend.downloads[0].succeed('/cache/one.mp3');
      await started;
      expect(m.source, '/cache/one.mp3');
      expect(m.current.name, 'one.mp3');

      final moved = m.next();
      await fx.backend.waitForDownloads(2);
      fx.backend.downloads[1].succeed('/cache/two.mp3');
      await moved;
      expect(m.source, '/cache/two.mp3');
      expect(fx.backend.released.map((k) => k.messageId), contains(1));
      m.dispose();
    },
  );

  test('a finished track moves on; the last one just stops', () async {
    final m = make();
    final s = m.start();
    await fx.backend.waitForDownloads(1);
    fx.backend.downloads[0].succeed('/cache/one.mp3');
    await s;
    final done = m.onCompleted();
    await fx.backend.waitForDownloads(2);
    fx.backend.downloads[1].succeed('/cache/two.mp3');
    await done;
    expect(m.current.name, 'two.mp3');
    await m.onCompleted();
    expect(m.current.name, 'two.mp3');
    expect(fx.backend.downloads, hasLength(2));
    m.dispose();
  });

  test('a failing track is reported as failed, not thrown', () async {
    final m = make();
    final s = m.start();
    await fx.backend.waitForDownloads(1);
    fx.backend.downloads[0].fail(StateError('x'));
    await s;
    expect(m.failed, isTrue);
    expect(m.source, isNull);
    expect(m.loading, isFalse);
    m.dispose();
  });

  test(
    'skipping while loading drops the stale track and releases it',
    () async {
      final m = make();
      final s = m.start();
      await fx.backend.waitForDownloads(1);
      final skipped = m.next();
      await fx.backend.waitForDownloads(2);
      // The first load finishes late.
      fx.backend.downloads[0].succeed('/cache/one.mp3');
      fx.backend.downloads[1].succeed('/cache/two.mp3');
      await s;
      await skipped;
      expect(m.source, '/cache/two.mp3');
      expect(fx.backend.released.map((k) => k.messageId), contains(1));
      m.dispose();
    },
  );

  test('shuffle and repeat toggles reach the queue', () async {
    final m = make();
    m.toggleShuffle();
    expect(m.queue.shuffle, isTrue);
    m.cycleRepeat();
    expect(m.queue.repeat, RepeatMode.all);
    m.cycleRepeat();
    m.cycleRepeat();
    expect(m.queue.repeat, RepeatMode.off);
    m.dispose();
  });
}
