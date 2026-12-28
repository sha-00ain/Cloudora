import 'dart:io';

import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/chat/story_viewer_page.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';

StoryItem _story(int id, {bool own = false}) => StoryItem(
  id: id,
  chatId: 9,
  fileId: id,
  isVideo: false,
  date: DateTime(2026),
  caption: 'cap$id',
  canDelete: own,
  canReply: !own,
  canSeeViewers: own,
  canPin: own,
  viewCount: 3,
);

Future<FakeChatGateway> _open(
  WidgetTester tester,
  List<StoryItem> items, {
  bool ghost = false,
}) async {
  final dir = Directory.systemTemp.createTempSync('story');
  addTearDown(() => dir.deleteSync(recursive: true));
  final g = FakeChatGateway();
  for (final s in items) {
    final f = File('${dir.path}/${s.id}.jpg')..writeAsBytesSync([1, 2, 3]);
    g.localPaths[s.fileId] = f.path;
  }
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: StoryViewerPage(
        gateway: g,
        chat: const StoryChat(chatId: 9, title: 'Ann', hasUnseen: true),
        items: items,
        ghost: ghost,
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return g;
}

void main() {
  testWidgets('shows the caption, marks seen and moves on with a tap', (
    tester,
  ) async {
    final g = await _open(tester, [_story(1), _story(2)]);
    expect(find.text('cap1'), findsOneWidget);
    expect(g.seenStories, [(9, 1)]);
    await tester.tapAt(const Offset(700, 300));
    await tester.pump();
    await tester.pump();
    expect(find.text('cap2'), findsOneWidget);
    expect(g.seenStories.last, (9, 2));
    await tester.tapAt(const Offset(10, 300));
    await tester.pump();
    await tester.pump();
    expect(find.text('cap1'), findsOneWidget);
  });

  testWidgets('ghost mode does not mark stories seen', (tester) async {
    final g = await _open(tester, [_story(1)], ghost: true);
    expect(g.seenStories, isEmpty);
  });

  testWidgets('reactions toggle and replies are sent', (tester) async {
    final g = await _open(tester, [_story(1)]);
    await tester.tap(find.byKey(const Key('story-react-🔥')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('story-react-🔥')));
    await tester.pump();
    expect(g.storyReactions, [(1, '🔥'), (1, null)]);
    await tester.enterText(find.byKey(const Key('story-reply')), 'nice');
    await tester.tap(find.byKey(const Key('story-reply-send')));
    await tester.pump();
    expect(g.storyReplies, [(1, 'nice')]);
  });

  testWidgets('own story: viewer list and delete', (tester) async {
    final g = await _open(tester, [_story(1, own: true), _story(2, own: true)]);
    g.storyViewerList = const [
      StoryViewer(userId: 5, name: 'Bob', reaction: '❤'),
    ];
    expect(find.byKey(const Key('story-reply')), findsNothing);
    await tester.tap(find.byKey(const Key('story-viewers-open')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('story-viewer-5')), findsOneWidget);
    Navigator.of(tester.element(find.byKey(const Key('story-viewers')))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const Key('story-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete story').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('story-delete-yes')));
    await tester.pump();
    await tester.pump();
    expect(g.deletedStories, [1]);
    expect(find.text('cap2'), findsOneWidget);
  });
}
