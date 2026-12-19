import 'package:cloudora/features/common/fast_scrollbar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('dragging the thumb scrolls and shows the label', (tester) async {
    final c = ScrollController();
    addTearDown(c.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FastScrollbar(
            controller: c,
            bottomInset: 0,
            labelAt: (f) => 'at ${(f * 100).round()}',
            child: ListView.builder(
              controller: c,
              itemCount: 200,
              itemBuilder: (_, i) => SizedBox(height: 50, child: Text('$i')),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final thumb = find.byKey(const Key('fast-scroll-thumb'));
    expect(thumb, findsOneWidget);
    final g = await tester.startGesture(tester.getCenter(thumb));
    await g.moveBy(const Offset(0, 200));
    await tester.pump();
    expect(find.byKey(const Key('fast-scroll-label')), findsOneWidget);
    expect(c.offset, greaterThan(0));
    await g.up();
    await tester.pump();
    expect(find.byKey(const Key('fast-scroll-label')), findsNothing);
  });
}
