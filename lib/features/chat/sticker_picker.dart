import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';

/// What the user picked in the sticker / GIF sheet.
sealed class StickerChoice {
  const StickerChoice();
}

final class PickedSticker extends StickerChoice {
  const PickedSticker(this.sticker);
  final StickerItem sticker;
}

final class PickedGif extends StickerChoice {
  const PickedGif(this.gif);
  final GifItem gif;
}

Future<StickerChoice?> pickStickerOrGif(
  BuildContext context,
  ChatGateway gateway,
) => showModalBottomSheet<StickerChoice>(
  context: context,
  isScrollControlled: true,
  builder: (_) => FractionallySizedBox(
    heightFactor: 0.6,
    child: StickerPicker(gateway: gateway),
  ),
);

/// Still stickers from the installed sets, and the saved GIFs. Animated and
/// video stickers are left out because the app has no player for them yet.
class StickerPicker extends StatefulWidget {
  const StickerPicker({super.key, required this.gateway});

  final ChatGateway gateway;

  @override
  State<StickerPicker> createState() => _StickerPickerState();
}

class _StickerPickerState extends State<StickerPicker> {
  var _gifs = false;
  List<StickerSetInfo>? _sets;
  int? _setId;
  List<StickerItem> _stickers = const [];
  List<GifItem> _gifList = const [];
  var _failed = false;
  var _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSets());
  }

  Future<void> _loadSets() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final sets = await widget.gateway.stickerSets();
      _sets = sets;
      if (sets.isNotEmpty) {
        _setId = sets.first.id;
        _stickers = await widget.gateway.stickersOf(sets.first.id);
      }
    } on Object {
      _failed = true;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _openSet(int id) async {
    setState(() {
      _setId = id;
      _loading = true;
    });
    try {
      _stickers = await widget.gateway.stickersOf(id);
    } on Object {
      _failed = true;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _openGifs() async {
    setState(() {
      _gifs = true;
      _loading = true;
      _failed = false;
    });
    try {
      _gifList = await widget.gateway.savedGifs();
    } on Object {
      _failed = true;
    }
    if (mounted) setState(() => _loading = false);
  }

  /// Copies the names of the installed sticker sets as a small JSON text.
  Future<void> _backup() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final names = [
      for (final s in _sets ?? const <StickerSetInfo>[])
        if (s.name.isNotEmpty) s.name,
    ];
    await Clipboard.setData(
      ClipboardData(
        text: jsonEncode(<String, Object?>{
          'cloudora': 'stickers',
          'sets': names,
        }),
      ),
    );
    messenger.showSnackBar(
      SnackBar(content: Text(l.stickerBackupCopied(names.length))),
    );
  }

  /// Installs the sticker sets named in a backup text found on the clipboard.
  Future<void> _restore() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    List<String> names = const [];
    try {
      final decoded = jsonDecode(data?.text ?? '');
      if (decoded is Map && decoded['sets'] is List) {
        names = [
          for (final n in decoded['sets'] as List)
            if (n is String && n.isNotEmpty) n,
        ];
      }
    } on FormatException {
      names = const [];
    }
    if (names.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(l.stickerRestoreInvalid)));
      return;
    }
    try {
      final n = await widget.gateway.restoreStickerSets(names);
      messenger.showSnackBar(SnackBar(content: Text(l.stickerRestored(n))));
      await _loadSets();
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.stickerRestoreInvalid)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Expanded(
                child: SegmentedButton<bool>(
                  key: const Key('sticker-mode'),
                  segments: [
                    ButtonSegment(value: false, label: Text(l.stickersTab)),
                    ButtonSegment(value: true, label: Text(l.gifsTab)),
                  ],
                  selected: {_gifs},
                  onSelectionChanged: (s) {
                    if (s.first) {
                      unawaited(_openGifs());
                    } else {
                      setState(() => _gifs = false);
                    }
                  },
                ),
              ),
              PopupMenuButton<String>(
                key: const Key('sticker-backup-menu'),
                onSelected: (v) =>
                    unawaited(v == 'backup' ? _backup() : _restore()),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    key: const Key('sticker-backup'),
                    value: 'backup',
                    child: Text(l.stickerBackup),
                  ),
                  PopupMenuItem(
                    key: const Key('sticker-restore'),
                    value: 'restore',
                    child: Text(l.stickerRestore),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (!_gifs && (_sets?.length ?? 0) > 1)
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final s in _sets!)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      key: Key('sticker-set-${s.id}'),
                      label: Text(s.title),
                      selected: _setId == s.id,
                      onSelected: (_) => unawaited(_openSet(s.id)),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(child: _body(l)),
      ],
    );
  }

  Widget _body(AppLocalizations l) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_failed) {
      return Center(
        child: TextButton(
          onPressed: () => unawaited(_loadSets()),
          child: Text(l.tryAgain),
        ),
      );
    }
    if (_gifs) {
      if (_gifList.isEmpty) return Center(child: Text(l.gifsEmpty));
      return GridView.count(
        crossAxisCount: 3,
        children: [
          for (final g in _gifList)
            InkWell(
              key: Key('gif-${g.fileId}'),
              onTap: () => Navigator.pop(context, PickedGif(g)),
              child: _Preview(
                gateway: widget.gateway,
                fileId: g.previewFileId,
                fallback: const Icon(Icons.gif_box_outlined, size: 40),
              ),
            ),
        ],
      );
    }
    if (_stickers.isEmpty) return Center(child: Text(l.stickersEmpty));
    return GridView.count(
      crossAxisCount: 4,
      children: [
        for (final s in _stickers)
          InkWell(
            key: Key('sticker-${s.fileId}'),
            onTap: () => Navigator.pop(context, PickedSticker(s)),
            child: _Preview(
              gateway: widget.gateway,
              fileId: s.fileId,
              fallback: Center(
                child: Text(s.emoji, style: const TextStyle(fontSize: 32)),
              ),
            ),
          ),
      ],
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({
    required this.gateway,
    required this.fileId,
    required this.fallback,
  });

  final ChatGateway gateway;
  final int? fileId;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    final id = fileId;
    if (id == null) return fallback;
    return FutureBuilder<String?>(
      future: gateway.localPath(id),
      builder: (context, snap) {
        final path = snap.data;
        if (path == null) return fallback;
        return Padding(
          padding: const EdgeInsets.all(4),
          child: Image.file(
            File(path),
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => fallback,
          ),
        );
      },
    );
  }
}
