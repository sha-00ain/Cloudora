import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/chat/download_manager.dart';
import 'package:cloudora/features/chat/media_gallery.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';

ChatMessage photo(int id) => ChatMessage(
  id: id,
  chatId: 1,
  senderName: 'Ann',
  outgoing: false,
  date: DateTime(2026, 1, 1, 12, id),
  kind: MessageKind.photo,
  text: '',
  attachment: ChatAttachment(
    fileId: id,
    name: 'p$id.jpg',
    size: 10,
    mime: 'image/jpeg',
  ),
);

Widget host(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

void main() {
  testWidgets('arrow keys, buttons and the preview strip change the picture', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final g = FakeChatGateway();
    await tester.pumpWidget(
      host(
        MediaGalleryPage(
          gateway: g,
          items: [photo(1), photo(2), photo(3), photo(4)],
          initialIndex: 1,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2 / 4'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('3 / 4'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('2 / 4'), findsOneWidget);

    await tester.tap(find.byKey(const Key('gallery-next')));
    await tester.pumpAndSettle();
    expect(find.text('3 / 4'), findsOneWidget);

    await tester.tap(find.byKey(const Key('gallery-thumb-0')));
    await tester.pumpAndSettle();
    expect(find.text('1 / 4'), findsOneWidget);
    expect(find.byKey(const Key('gallery-prev')), findsNothing);
  });

  testWidgets('download button queues the file', (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final g = FakeChatGateway();
    await tester.pumpWidget(
      host(MediaGalleryPage(gateway: g, items: [photo(7)], initialIndex: 0)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('gallery-strip')), findsNothing);
    await tester.tap(find.byKey(const Key('gallery-download')));
    await tester.pump();
    expect(g.started, [7]);
    // Stop the manager's poll timer so no timer outlives the test.
    await DownloadManager.of(g).cancel(7);
  });
}
