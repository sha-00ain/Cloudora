import 'dart:math';

import 'package:cloudora/domain/media/playlist_queue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  PlaylistQueue q({int start = 0}) =>
      PlaylistQueue(['a', 'b', 'c'], start: start, random: Random(1));

  test('plays in order and stops at the end', () {
    final p = q();
    expect(p.current, 'a');
    expect(p.next(), 'b');
    expect(p.next(), 'c');
    expect(p.next(), isNull);
    expect(p.current, 'c');
  });

  test('previous stays on the first track unless repeat-all', () {
    final p = q();
    expect(p.previous(), 'a');
    p.repeat = PlaylistRepeat.all;
    expect(p.previous(), 'c');
  });

  test('repeat all wraps; repeat one repeats only when a track ends', () {
    final p = q(start: 2)..repeat = PlaylistRepeat.all;
    expect(p.next(), 'a');
    p.repeat = PlaylistRepeat.one;
    expect(p.next(auto: true), 'a');
    expect(p.next(), 'b', reason: 'a tap on next still moves on');
  });

  test('shuffle keeps the current track first and plays each track once', () {
    final p = q(start: 1)..setShuffle(true);
    expect(p.current, 'b');
    final seen = [p.current];
    for (var n = p.next(); n != null; n = p.next()) {
      seen.add(n);
    }
    expect(seen.toSet(), {'a', 'b', 'c'});
    expect(seen, hasLength(3));
  });

  test('turning shuffle off keeps the current track and natural order', () {
    final p = q()..setShuffle(true);
    p.next();
    final cur = p.current;
    p.setShuffle(false);
    expect(p.current, cur);
    expect(p.playOrder, ['a', 'b', 'c']);
  });

  test('jumpTo selects a track; unknown ids are refused', () {
    final p = q();
    expect(p.jumpTo('c'), isTrue);
    expect(p.current, 'c');
    expect(p.jumpTo('zzz'), isFalse);
    expect(p.current, 'c');
  });
}
