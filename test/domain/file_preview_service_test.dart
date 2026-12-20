import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/domain/preview/file_preview_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/files_fixture.dart';
import '../support/index_harness.dart';
import '../support/transfer_fakes.dart';

void main() {
  late IndexHarness h;
  late FakeTransferBackend backend;
  late FakePreviewReader reader;
  late FilePreviewService svc;
  setUp(() {
    h = IndexHarness();
    backend = FakeTransferBackend();
    reader = FakePreviewReader();
    svc = FilePreviewService(backend: backend, files: h.files, reader: reader);
  });
  tearDown(() => h.dispose());

  test('classification by type and size', () async {
    FileRecord rec(String n, int size, [String mime = 'application/x-x']) =>
        FileRecord(
          id: 'i',
          folderId: null,
          name: n,
          size: size,
          mimeType: mime,
          remote: const RemoteKey(1, 1),
          remoteUniqueId: 'u',
          state: FileState.present,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
          trashedAt: null,
        );
    expect(FilePreviewService.classify(rec('a.png', 10)), PreviewKind.image);
    expect(
      FilePreviewService.classify(rec('a.png', maxImagePreviewBytes + 1)),
      PreviewKind.tooLarge,
    );
    expect(FilePreviewService.classify(rec('a.md', 10)), PreviewKind.text);
    expect(
      FilePreviewService.classify(rec('x', 10, 'text/plain')),
      PreviewKind.text,
    );
    expect(
      FilePreviewService.classify(rec('a.zip', 10)),
      PreviewKind.unsupported,
    );
  });

  test('unsupported files are not downloaded', () async {
    final f = await h.addFile('a.zip');
    final p = await svc.open(f);
    expect(p.kind, PreviewKind.unsupported);
    expect(backend.downloadKeys, isEmpty);
  });

  test('video, audio and PDF open in-app and are released on close', () async {
    final kinds = {
      'clip.mp4': PreviewKind.video,
      'song.mp3': PreviewKind.audio,
      'paper.pdf': PreviewKind.pdf,
    };
    for (final e in kinds.entries) {
      final f = await h.addFile(
        e.key,
        message: 20 + kinds.keys.toList().indexOf(e.key),
      );
      final before = backend.downloads.length;
      final open = svc.open(f);
      await backend.waitForDownloads(before + 1);
      backend.downloads.last.succeed('/cache/${e.key}');
      final p = await open;
      expect(p.kind, e.value, reason: e.key);
      expect(p.path, '/cache/${e.key}');
      await p.release();
    }
    expect(backend.released, hasLength(3));
  });

  test('Office documents go to the system app and stay cached', () async {
    final f = await h.addFile('report.docx', message: 40);
    final open = svc.open(f);
    await backend.waitForDownloads(1);
    backend.downloads.single.succeed('/cache/report.docx');
    final p = await open;
    expect(p.kind, PreviewKind.external);
    await p.release();
    expect(backend.released, isEmpty);
  });

  test('an image is fetched, marked opened, and released on close', () async {
    final f = await h.addFile('a.png', message: 9);
    final open = svc.open(f);
    await backend.waitForDownloads(1);
    backend.downloads.single.succeed('/cache/a.png');
    final p = await open;
    expect(p.kind, PreviewKind.image);
    expect(p.path, '/cache/a.png');
    expect((await h.files.get(f.id))!.lastOpenedAt, isNotNull);
    expect(backend.released, isEmpty);
    await p.release();
    expect(backend.released, [f.remote]);
  });

  test('text is read and the cache copy released immediately', () async {
    final f = await h.addFile('n.txt', message: 3);
    reader.text = 'hi there';
    final open = svc.open(f);
    await backend.waitForDownloads(1);
    backend.downloads.single.succeed('/cache/n.txt');
    final p = await open;
    expect(p.kind, PreviewKind.text);
    expect(p.text, 'hi there');
    expect(backend.released, [f.remote]);
  });

  test('a failed download surfaces and nothing is marked opened', () async {
    final f = await h.addFile('a.png');
    final open = svc.open(f);
    await backend.waitForDownloads(1);
    backend.downloads.single.fail(StateError('net'));
    await expectLater(open, throwsA(anything));
    expect((await h.files.get(f.id))!.lastOpenedAt, isNull);
  });
}
