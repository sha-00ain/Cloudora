import 'package:flutter/material.dart';

/// A Google-Photos-style scrubber: a slim thumb on the right edge that can
/// be dragged to jump through a long list or grid, with an optional label
/// bubble (for example the date) that follows the finger.
///
/// [controller] must be attached to the scrollable inside [child].
class FastScrollbar extends StatefulWidget {
  const FastScrollbar({
    required this.controller,
    required this.child,
    this.labelAt,
    this.topInset = 0,
    this.bottomInset = 96,
    super.key,
  });

  final ScrollController controller;
  final Widget child;

  /// Text for the bubble at scroll [fraction] (0 = top, 1 = bottom).
  final String? Function(double fraction)? labelAt;

  /// Space kept free above/below the track (header, floating nav bar).
  final double topInset;
  final double bottomInset;

  @override
  State<FastScrollbar> createState() => _FastScrollbarState();
}

class _FastScrollbarState extends State<FastScrollbar> {
  static const _thumbHeight = 44.0;
  bool _dragging = false;
  bool _visible = false;
  double _fraction = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_sync);
    // The list's extent is only known after the first layout.
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  @override
  void didUpdateWidget(FastScrollbar old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_sync);
      widget.controller.addListener(_sync);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    super.dispose();
  }

  bool get _scrollable =>
      widget.controller.hasClients &&
      widget.controller.position.maxScrollExtent > 0;

  void _sync() {
    if (_dragging || !mounted) return;
    final c = widget.controller;
    if (!c.hasClients) return;
    final max = c.position.maxScrollExtent;
    final f = max <= 0 ? 0.0 : (c.offset / max).clamp(0.0, 1.0);
    final show = max > 0;
    if (f != _fraction || show != _visible) {
      setState(() {
        _fraction = f;
        _visible = show;
      });
    }
  }

  void _drag(double dy, double track) {
    final c = widget.controller;
    if (!c.hasClients || track <= 0) return;
    final f = ((dy - _thumbHeight / 2) / track).clamp(0.0, 1.0);
    setState(() => _fraction = f);
    c.jumpTo(f * c.position.maxScrollExtent);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final track =
            (box.maxHeight -
                    widget.topInset -
                    widget.bottomInset -
                    _thumbHeight)
                .clamp(0.0, double.infinity);
        final top = widget.topInset + _fraction * track;
        final label = _dragging ? widget.labelAt?.call(_fraction) : null;
        return Stack(
          children: [
            NotificationListener<ScrollMetricsNotification>(
              onNotification: (_) {
                // Content size changed (items loaded): show or hide the thumb.
                WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
                return false;
              },
              child: widget.child,
            ),
            if (_visible && _scrollable && track > 0)
              Positioned(
                right: 0,
                top: top,
                child: GestureDetector(
                  key: const Key('fast-scroll-thumb'),
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: (d) {
                    setState(() => _dragging = true);
                  },
                  onVerticalDragUpdate: (d) {
                    // Convert the global position to the track's local one.
                    final rb = context.findRenderObject() as RenderBox;
                    final local = rb.globalToLocal(d.globalPosition).dy;
                    _drag(local - widget.topInset, track);
                  },
                  onVerticalDragEnd: (_) {
                    setState(() => _dragging = false);
                    _sync();
                  },
                  onVerticalDragCancel: () => setState(() => _dragging = false),
                  child: SizedBox(
                    width: 28,
                    height: _thumbHeight,
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.centerRight,
                      children: [
                        if (label != null && label.isNotEmpty)
                          Positioned(
                            right: 24,
                            child: Material(
                              key: const Key('fast-scroll-label'),
                              color: scheme.inverseSurface,
                              borderRadius: BorderRadius.circular(16),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  style: TextStyle(
                                    color: scheme.onInverseSurface,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          right: 3,
                          child: Container(
                            width: _dragging ? 8 : 5,
                            height: _dragging ? _thumbHeight : 32,
                            decoration: BoxDecoration(
                              color: _dragging
                                  ? scheme.primary
                                  : scheme.outline.withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
