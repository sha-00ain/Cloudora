import 'dart:async';

import 'package:flutter/material.dart';

/// A 3x3 dot grid: drag across the dots to draw a pattern. [onComplete]
/// gets the dots touched (0..8, row by row) when the finger lifts.
class PatternPad extends StatefulWidget {
  const PatternPad({
    required this.onComplete,
    this.size = 240,
    this.error = false,
    super.key,
  });

  final ValueChanged<List<int>> onComplete;
  final double size;

  /// Draws the pattern in the error colour (a wrong pattern).
  final bool error;

  @override
  State<PatternPad> createState() => _PatternPadState();
}

class _PatternPadState extends State<PatternPad> {
  final _path = <int>[];
  Offset? _finger;
  Timer? _clear;

  @override
  void dispose() {
    _clear?.cancel();
    super.dispose();
  }

  static Offset _center(int i, double size) {
    final cell = size / 3;
    return Offset((i % 3 + 0.5) * cell, (i ~/ 3 + 0.5) * cell);
  }

  int? _hit(Offset p) {
    final radius = widget.size / 3 * 0.32;
    for (var i = 0; i < 9; i++) {
      if ((p - _center(i, widget.size)).distance <= radius) return i;
    }
    return null;
  }

  void _touch(Offset p) {
    final h = _hit(p);
    setState(() {
      _finger = p;
      if (h != null && !_path.contains(h)) _path.add(h);
    });
  }

  void _start(Offset p) {
    _clear?.cancel();
    _path.clear();
    _touch(p);
  }

  void _end() {
    final done = List<int>.of(_path);
    setState(() => _finger = null);
    if (done.isNotEmpty) widget.onComplete(done);
    _clear?.cancel();
    _clear = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(_path.clear);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      key: const Key('pattern-pad'),
      onPanStart: (d) => _start(d.localPosition),
      onPanUpdate: (d) => _touch(d.localPosition),
      onPanEnd: (_) => _end(),
      onPanCancel: _end,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _PatternPainter(
            path: List<int>.of(_path),
            finger: _finger,
            color: widget.error ? scheme.error : scheme.primary,
            idle: scheme.outline,
          ),
        ),
      ),
    );
  }
}

class _PatternPainter extends CustomPainter {
  _PatternPainter({
    required this.path,
    required this.finger,
    required this.color,
    required this.idle,
  });

  final List<int> path;
  final Offset? finger;
  final Color color;
  final Color idle;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color.withValues(alpha: 0.6)
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    Offset at(int i) => _PatternPadState._center(i, size.width);
    for (var i = 1; i < path.length; i++) {
      canvas.drawLine(at(path[i - 1]), at(path[i]), line);
    }
    final f = finger;
    if (path.isNotEmpty && f != null) canvas.drawLine(at(path.last), f, line);
    for (var i = 0; i < 9; i++) {
      final on = path.contains(i);
      canvas.drawCircle(
        at(i),
        on ? 12 : 8,
        Paint()..color = on ? color : idle,
      );
      if (on) {
        canvas.drawCircle(
          at(i),
          22,
          Paint()
            ..color = color.withValues(alpha: 0.25)
            ..style = PaintingStyle.fill,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_PatternPainter old) =>
      old.path.length != path.length ||
      old.finger != finger ||
      old.color != color;
}
