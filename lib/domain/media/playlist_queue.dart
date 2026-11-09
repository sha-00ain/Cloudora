import 'dart:math';

enum PlaylistRepeat { off, all, one }

/// Order of play for the music player: next / previous, shuffle and repeat.
/// Pure logic; it only knows ids.
final class PlaylistQueue {
  PlaylistQueue(List<String> ids, {int start = 0, Random? random})
    : _ids = List.unmodifiable(ids),
      _random = random ?? Random() {
    assert(ids.isNotEmpty, 'A playlist needs at least one track.');
    _order = List.generate(_ids.length, (i) => i);
    _pos = start.clamp(0, _ids.length - 1);
  }

  final List<String> _ids;
  final Random _random;
  late List<int> _order;
  late int _pos;

  bool _shuffle = false;
  PlaylistRepeat repeat = PlaylistRepeat.off;

  List<String> get ids => _ids;
  bool get shuffle => _shuffle;
  String get current => _ids[_order[_pos]];
  int get length => _ids.length;

  /// The tracks in play order (what "up next" shows).
  List<String> get playOrder => [for (final i in _order) _ids[i]];

  void setShuffle(bool on) {
    if (on == _shuffle) return;
    final cur = _order[_pos];
    _shuffle = on;
    if (on) {
      final rest = [
        for (var i = 0; i < _ids.length; i++)
          if (i != cur) i,
      ]..shuffle(_random);
      _order = [cur, ...rest];
      _pos = 0;
    } else {
      _order = List.generate(_ids.length, (i) => i);
      _pos = cur;
    }
  }

  /// Makes [id] the current track. False when it is not in the playlist.
  bool jumpTo(String id) {
    final idx = _ids.indexOf(id);
    if (idx < 0) return false;
    _pos = _order.indexOf(idx);
    return true;
  }

  /// The next track, or null at the end (with repeat off). With [auto] true
  /// (a track just finished) repeat-one plays the same track again; a tap on
  /// "next" always moves on.
  String? next({bool auto = false}) {
    if (auto && repeat == PlaylistRepeat.one) return current;
    if (_pos + 1 < _order.length) {
      _pos++;
      return current;
    }
    if (repeat == PlaylistRepeat.all) {
      _pos = 0;
      return current;
    }
    return null;
  }

  /// The previous track; at the start it wraps only with repeat-all,
  /// otherwise it stays on the first track.
  String previous() {
    if (_pos > 0) {
      _pos--;
    } else if (repeat == PlaylistRepeat.all) {
      _pos = _order.length - 1;
    }
    return current;
  }
}
