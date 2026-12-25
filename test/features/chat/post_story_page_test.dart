import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/chat/post_story_page.dart';
import 'package:cloudora/features/files/file_picker_port.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';

class _Picker implements FilePickerPort {
  @override
  Future<List<String>> pickFiles() async => ['/x/pic.jpg'];
  @override
  Future<String?> pickImage() async => null;
}

void main() {
  testWidgets('pick, choose audience and post', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final g = FakeChatGateway();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PostStoryPage(gateway: g, picker: _Picker()),
      ),
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('story-post')))
          .onPressed,
      isNull,
    );
    await tester.tap(find.byKey(const Key('story-pick')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('story-caption')), 'hello');
    await tester.tap(find.byKey(const Key('story-audience')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close friends').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('story-post')));
    await tester.pumpAndSettle();
    expect(g.postedStories.single.path, '/x/pic.jpg');
    expect(g.postedStories.single.caption, 'hello');
    expect(g.postedStories.single.audience, StoryAudience.closeFriends);
    expect(g.postedStories.single.period, 86400);
  });
}
