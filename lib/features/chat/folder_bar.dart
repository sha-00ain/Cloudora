import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';

/// The chat folder tabs. Swipe on a phone; on a PC the mouse wheel scrolls
/// them sideways, and left / right buttons appear when there is more to see.
class FolderBar extends StatefulWidget {
  const FolderBar({
    required this.allLabel,
    required this.folders,
    required this.selectedId,
    required this.onSelect,
    super.key,
  });

  final String allLabel;
  final List<ChatFolder> folders;
  final int? selectedId;
  final void Function(int? id) onSelect;

  @override
  State<FolderBar> createState() => _FolderBarState();
}

class _FolderBarState extends State<FolderBar> {
  final _scroll = ScrollController();
  bool _canLeft = false;
  bool _canRight = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_update);
    WidgetsBinding.instance.addPostFrameCallback((_) => _update());
  }

  @override
  void didUpdateWidget(FolderBar old) {
    super.didUpdateWidget(old);
    WidgetsBinding.instance.addPostFrameCallback((_) => _update());
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_update)
      ..dispose();
    super.dispose();
  }

  void _update() {
    if (!mounted || !_scroll.hasClients) return;
    final pos = _scroll.position;
    final left = pos.pixels > 1;
    final right = pos.pixels < pos.maxScrollExtent - 1;
    if (left != _canLeft || right != _canRight) {
      setState(() {
        _canLeft = left;
        _canRight = right;
      });
    }
  }

  void _by(double delta) {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    _scroll.animateTo(
      (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  void _wheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || !_scroll.hasClients) return;
    final pos = _scroll.position;
    final d = e.scrollDelta.dx != 0 ? e.scrollDelta.dx : e.scrollDelta.dy;
    _scroll.jumpTo((pos.pixels + d).clamp(0.0, pos.maxScrollExtent));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          if (_canLeft)
            IconButton(
              key: const Key('folders-left'),
              tooltip: l.folderScrollLeft,
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.chevron_left),
              onPressed: () => _by(-240),
            )
          else
            const SizedBox(width: 8),
          Expanded(
            child: Listener(
              onPointerSignal: _wheel,
              child: ListView(
                key: const Key('chat-folders'),
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                children: [
                  FolderChip(
                    key: const Key('folder-all'),
                    label: widget.allLabel,
                    selected: widget.selectedId == null,
                    onTap: () => widget.onSelect(null),
                  ),
                  for (final f in widget.folders)
                    FolderChip(
                      key: Key('folder-${f.id}'),
                      label: f.title,
                      selected: widget.selectedId == f.id,
                      onTap: () => widget.onSelect(f.id),
                    ),
                ],
              ),
            ),
          ),
          if (_canRight)
            IconButton(
              key: const Key('folders-right'),
              tooltip: l.folderScrollRight,
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.chevron_right),
              onPressed: () => _by(240),
            )
          else
            const SizedBox(width: 8),
        ],
      ),
    );
  }
}

class FolderChip extends StatelessWidget {
  const FolderChip({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(end: 8),
    child: ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    ),
  );
}
