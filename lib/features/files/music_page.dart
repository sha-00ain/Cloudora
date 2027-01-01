import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../core/format_bytes.dart';
import '../../domain/index/index_models.dart';
import '../../domain/media/playlist_queue.dart';
import '../../l10n/app_localizations.dart';
import 'media_viewers.dart';
import 'music_controller.dart';

typedef MusicPlayerBuilder =
    Widget Function(String source, VoidCallback onCompleted);

Widget _defaultPlayer(String source, VoidCallback onCompleted) =>
    MediaViewer(source: source, audio: true, onCompleted: onCompleted);

/// Plays the Drive's audio files one after another.
class MusicPage extends StatefulWidget {
  const MusicPage({
    required this.controller,
    this.playerBuilder = _defaultPlayer,
    super.key,
  });

  final MusicController controller;

  /// Replaced in tests (the real player needs libmpv).
  final MusicPlayerBuilder playerBuilder;

  @override
  State<MusicPage> createState() => _MusicPageState();
}

class _MusicPageState extends State<MusicPage> {
  MusicController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.start();
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.musicTitle)),
      body: ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final src = c.source;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(Gaps.md),
                child: Text(
                  c.current.name,
                  key: const Key('music-current'),
                  style: Theme.of(context).textTheme.titleMedium,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              SizedBox(
                height: 160,
                child: c.loading
                    ? const Center(child: CircularProgressIndicator())
                    : c.failed || src == null
                    ? Center(
                        child: Text(
                          l.musicFailed,
                          key: const Key('music-failed'),
                        ),
                      )
                    : KeyedSubtree(
                        key: ValueKey('${c.current.id}|$src'),
                        child: widget.playerBuilder(src, c.onCompleted),
                      ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    key: const Key('music-shuffle'),
                    tooltip: l.musicShuffle,
                    isSelected: c.queue.shuffle,
                    icon: const Icon(Icons.shuffle),
                    onPressed: c.toggleShuffle,
                  ),
                  IconButton(
                    key: const Key('music-prev'),
                    tooltip: l.musicPrevious,
                    icon: const Icon(Icons.skip_previous),
                    onPressed: c.previous,
                  ),
                  IconButton(
                    key: const Key('music-next'),
                    tooltip: l.musicNext,
                    icon: const Icon(Icons.skip_next),
                    onPressed: c.next,
                  ),
                  IconButton(
                    key: const Key('music-repeat'),
                    tooltip: l.musicRepeat,
                    isSelected: c.queue.repeat != PlaylistRepeat.off,
                    icon: Icon(
                      c.queue.repeat == PlaylistRepeat.one
                          ? Icons.repeat_one
                          : Icons.repeat,
                    ),
                    onPressed: c.cycleRepeat,
                  ),
                ],
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  children: [
                    for (final t in c.tracks) _trackTile(t),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _trackTile(FileRecord t) {
    final playing = t.id == c.current.id;
    return ListTile(
      key: Key('track-${t.id}'),
      selected: playing,
      leading: Icon(playing ? Icons.graphic_eq : Icons.music_note_outlined),
      title: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Text(formatBytes(t.size)),
      onTap: () => c.playTrack(t.id),
    );
  }
}
