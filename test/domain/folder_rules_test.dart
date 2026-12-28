import 'package:cloudora/domain/index/folder_rules.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/index_harness.dart';

void main() {
  late IndexHarness h;
  late FolderRules rules;

  setUp(() {
    h = IndexHarness();
    rules = FolderRules(meta: h.db, files: h.files, folders: h.folders);
  });
  tearDown(() => h.dispose());

  Future<String?> folderOf(String id) async =>
      (await h.files.get(id))!.folderId;

  test('add, list, remove and persistence', () async {
    await rules.add(
      const FolderRule(
        kind: RuleKind.extension,
        value: 'PDF',
        folderPath: ['Docs', 'PDF'],
      ),
    );
    await rules.add(
      const FolderRule(
        kind: RuleKind.extension,
        value: 'pdf',
        folderPath: ['Docs', 'PDF'],
      ),
    );
    final all = await rules.rules();
    expect(
      all,
      hasLength(1),
      reason: 'duplicates are ignored, value is lower-cased',
    );
    expect(all.single.value, 'pdf');
    expect(all.single.folderPath, ['Docs', 'PDF']);
    await rules.removeAt(5); // out of range: nothing happens
    await rules.removeAt(0);
    expect(await rules.rules(), isEmpty);
  });

  test('invalid rules are refused', () async {
    await expectLater(
      rules.add(
        const FolderRule(
          kind: RuleKind.extension,
          value: '',
          folderPath: ['A'],
        ),
      ),
      throwsArgumentError,
    );
    await expectLater(
      rules.add(
        const FolderRule(
          kind: RuleKind.extension,
          value: 'pdf',
          folderPath: [' ', ''],
        ),
      ),
      throwsArgumentError,
    );
    await expectLater(
      rules.add(
        const FolderRule(
          kind: RuleKind.category,
          value: 'cats',
          folderPath: ['A'],
        ),
      ),
      throwsArgumentError,
    );
  });

  test('apply moves matching top-level files, first rule wins', () async {
    final pdf = await h.addFile('Report.PDF', message: 1);
    final photo = await h.addFile('cat.jpg', message: 2);
    final invoice = await h.addFile('invoice-2026.pdf', message: 3);
    final other = await h.addFile('notes.xyz', message: 4);
    await rules.add(
      const FolderRule(
        kind: RuleKind.nameContains,
        value: 'invoice',
        folderPath: ['Money'],
      ),
    );
    await rules.add(
      const FolderRule(
        kind: RuleKind.extension,
        value: '.pdf',
        folderPath: ['Docs'],
      ),
    );
    await rules.add(
      const FolderRule(
        kind: RuleKind.category,
        value: 'image',
        folderPath: ['Pictures', '2026'],
      ),
    );

    final report = await rules.apply();
    expect(report.moved, 3);
    expect(report.failed, 0);
    expect(await folderOf(pdf.id), await h.folders.ensurePath(['Docs']));
    expect(await folderOf(invoice.id), await h.folders.ensurePath(['Money']));
    expect(
      await folderOf(photo.id),
      await h.folders.ensurePath(['Pictures', '2026']),
    );
    expect(await folderOf(other.id), isNull);
  });

  test('files already in a folder or in the trash are left alone', () async {
    final folder = await h.folders.ensurePath(['Mine']);
    final filed = await h.addFile('a.pdf', message: 1, folderId: folder);
    final trashed = await h.addFile('b.pdf', message: 2);
    await h.files.trash(trashed.id);
    await rules.add(
      const FolderRule(
        kind: RuleKind.extension,
        value: 'pdf',
        folderPath: ['Docs'],
      ),
    );
    expect((await rules.apply()).moved, 0);
    expect(await folderOf(filed.id), folder);
    expect(await folderOf(trashed.id), isNull);
  });

  test(
    'without rules apply does nothing, and a second run moves nothing',
    () async {
      await h.addFile('a.pdf', message: 1);
      expect((await rules.apply()).moved, 0);
      await rules.add(
        const FolderRule(
          kind: RuleKind.extension,
          value: 'pdf',
          folderPath: ['Docs'],
        ),
      );
      expect((await rules.apply()).moved, 1);
      expect((await rules.apply()).moved, 0);
    },
  );

  test('corrupt saved rules read as empty', () async {
    await h.db.write(FolderRules.metaKey, '{not json');
    expect(await rules.rules(), isEmpty);
  });
}
