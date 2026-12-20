import 'package:cloudora/domain/preview/share_source.dart';
import 'package:cloudora/features/chat/chat_list_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_chat_gateway.dart';

void main() {
  group('local chat folders', () {
    late ChatListController c;
    String? saved;

    setUp(() async {
      final g = FakeChatGateway()
        ..chats = [summary(1, title: 'Ann'), summary(2, title: 'Bob')];
      c = ChatListController(g)..onLocalFoldersChanged = (json) => saved = json;
      await c.start();
    });

    tearDown(() => c.dispose());

    test('create, show, edit, rename and delete', () async {
      final id = c.createLocalFolder('Mine', [2]);
      expect(id, lessThan(0));
      expect(c.allFolders.map((f) => f.title), contains('Mine'));
      await c.selectFolder(id);
      expect(c.chats.map((x) => x.title), ['Bob']);

      c.setChatInLocalFolder(id, 1, included: true);
      expect(c.chats.map((x) => x.title).toSet(), {'Ann', 'Bob'});
      c.setChatInLocalFolder(id, 2, included: false);
      expect(c.chats.map((x) => x.title), ['Ann']);

      c.renameLocalFolder(id, 'Renamed');
      expect(c.allFolders.last.title, 'Renamed');
      expect(LocalChatFolder.decode(saved!).single.chatIds, [1]);

      c.deleteLocalFolder(id);
      expect(c.selectedFolderId, isNull);
      expect(c.localFolders, isEmpty);
    });

    test('folders survive a restart and ids never repeat', () {
      final a = c.createLocalFolder('A', const []);
      final b = c.createLocalFolder('B', const []);
      expect(a, isNot(b));
      final back = LocalChatFolder.decode(saved!);
      expect(back.map((f) => f.title), ['A', 'B']);
      expect(LocalChatFolder.decode('not json'), isEmpty);
    });
  });

  test('part names are recognised', () {
    expect(splitPartName('movie.mkv.part001'), ('movie.mkv', 1));
    expect(splitPartName('movie.mkv'), isNull);
  });
}
