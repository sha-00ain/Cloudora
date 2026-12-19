import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../data/io/external_launcher.dart';
import '../../domain/chat/chat_models.dart';

/// The address a tapped entity opens, or `null` when it does nothing.
Uri? entityTarget(TextEntity e, String text) {
  final end = (e.offset + e.length).clamp(0, text.length);
  final start = e.offset.clamp(0, end);
  final raw = text.substring(start, end);
  switch (e.kind) {
    case EntityKind.textUrl:
      return Uri.tryParse(e.url ?? '');
    case EntityKind.url:
      final withScheme = raw.contains('://') ? raw : 'https://$raw';
      return Uri.tryParse(withScheme);
    case EntityKind.mention:
      return raw.startsWith('@')
          ? Uri.tryParse('https://t.me/${raw.substring(1)}')
          : null;
    case EntityKind.email:
      return Uri.tryParse('mailto:$raw');
    case EntityKind.phone:
      return Uri.tryParse('tel:${raw.replaceAll(RegExp(r'[^0-9+]'), '')}');
    default:
      return null;
  }
}

/// Message text with Telegram's formatting: bold, italic, underline,
/// strikethrough, code, spoilers (tap to show) and tappable links.
class FormattedText extends StatefulWidget {
  const FormattedText({
    required this.text,
    required this.entities,
    this.launcher = const SystemLauncher(),
    this.onLink,
    this.style,
    super.key,
  });

  final String text;
  final List<TextEntity> entities;
  final ExternalLauncher launcher;

  /// Gets a tapped address first; returns true when it handled it (for
  /// example a t.me chat link opened inside the app).
  final Future<bool> Function(Uri uri)? onLink;
  final TextStyle? style;

  @override
  State<FormattedText> createState() => _FormattedTextState();
}

class _FormattedTextState extends State<FormattedText> {
  final _recognizers = <TapGestureRecognizer>[];
  bool _spoilersShown = false;

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  TapGestureRecognizer _tap(VoidCallback f) {
    final r = TapGestureRecognizer()..onTap = f;
    _recognizers.add(r);
    return r;
  }

  List<InlineSpan> _spans(BuildContext context) {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
    final text = widget.text;
    final ents = [
      for (final e in widget.entities)
        if (e.offset >= 0 && e.offset < text.length) e,
    ];
    final cuts = <int>{0, text.length};
    for (final e in ents) {
      cuts
        ..add(e.offset)
        ..add((e.offset + e.length).clamp(0, text.length));
    }
    final points = cuts.toList()..sort();
    final scheme = Theme.of(context).colorScheme;
    final out = <InlineSpan>[];
    for (var i = 0; i + 1 < points.length; i++) {
      final a = points[i];
      final b = points[i + 1];
      if (a == b) continue;
      final active = [
        for (final e in ents)
          if (e.offset <= a && a < e.offset + e.length) e,
      ];
      var style = const TextStyle();
      Uri? target;
      var spoiler = false;
      for (final e in active) {
        switch (e.kind) {
          case EntityKind.bold:
            style = style.copyWith(fontWeight: FontWeight.w700);
          case EntityKind.italic:
            style = style.copyWith(fontStyle: FontStyle.italic);
          case EntityKind.underline:
            style = style.copyWith(
              decoration: TextDecoration.combine([
                if (style.decoration != null) style.decoration!,
                TextDecoration.underline,
              ]),
            );
          case EntityKind.strike:
            style = style.copyWith(
              decoration: TextDecoration.combine([
                if (style.decoration != null) style.decoration!,
                TextDecoration.lineThrough,
              ]),
            );
          case EntityKind.code:
          case EntityKind.pre:
            style = style.copyWith(
              fontFamily: 'monospace',
              backgroundColor: scheme.surfaceContainerHighest,
            );
          case EntityKind.spoiler:
            spoiler = true;
          case EntityKind.hashtag:
          case EntityKind.botCommand:
            style = style.copyWith(color: scheme.primary);
          case EntityKind.url:
          case EntityKind.textUrl:
          case EntityKind.mention:
          case EntityKind.email:
          case EntityKind.phone:
            style = style.copyWith(color: scheme.primary);
            target ??= entityTarget(e, text);
        }
      }
      final piece = text.substring(a, b);
      if (spoiler && !_spoilersShown) {
        out.add(
          TextSpan(
            text: piece,
            style: style.copyWith(
              color: Colors.transparent,
              backgroundColor: scheme.onSurface.withValues(alpha: 0.35),
            ),
            recognizer: _tap(() => setState(() => _spoilersShown = true)),
          ),
        );
      } else {
        final t = target;
        out.add(
          TextSpan(
            text: piece,
            style: style,
            recognizer: t == null ? null : _tap(() => unawaited(_openLink(t))),
          ),
        );
      }
    }
    return out;
  }

  Future<void> _openLink(Uri uri) async {
    final handler = widget.onLink;
    if (handler != null && await handler(uri)) return;
    await widget.launcher.open(uri);
  }

  @override
  Widget build(BuildContext context) => SelectableText.rich(
    TextSpan(children: _spans(context)),
    style: widget.style,
  );
}
