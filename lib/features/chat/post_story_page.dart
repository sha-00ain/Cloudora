import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import '../files/file_picker_port.dart';

/// Pick a photo or video, choose who sees it and for how long, and post it.
class PostStoryPage extends StatefulWidget {
  const PostStoryPage({
    required this.gateway,
    this.picker,
    this.initialPath,
    this.initialCaption = '',
    this.linkUrl = '',
    super.key,
  });

  /// A file and caption already chosen (for example by a mini app).
  final String? initialPath;
  final String initialCaption;

  /// A link to put on the story (shown as a link sticker when Telegram allows).
  final String linkUrl;

  final ChatGateway gateway;

  /// Defaults to the app's picker.
  final FilePickerPort? picker;

  @override
  State<PostStoryPage> createState() => _PostStoryPageState();
}

class _PostStoryPageState extends State<PostStoryPage> {
  final _caption = TextEditingController();
  String? _path;
  StoryAudience _audience = StoryAudience.everyone;
  int _period = 86400;
  bool _keep = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _path = widget.initialPath;
    _caption.text = widget.initialCaption.length > 200
        ? widget.initialCaption.substring(0, 200)
        : widget.initialCaption;
  }

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final picker =
        widget.picker ??
        AppScope.maybeOf(context)?.filePicker ??
        const PlatformFilePicker();
    final paths = await picker.pickFiles();
    if (paths.isNotEmpty && mounted) setState(() => _path = paths.first);
  }

  Future<void> _post() async {
    final path = _path;
    if (path == null || _busy) return;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => _busy = true);
    try {
      await widget.gateway.postStory(
        path: path,
        caption: _caption.text.trim(),
        audience: _audience,
        periodSeconds: _period,
        keepOnProfile: _keep,
        linkUrl: widget.linkUrl,
      );
      messenger.showSnackBar(SnackBar(content: Text(l.storyPosted)));
      nav.pop(true);
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.storyFailed)));
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final name = _path == null ? null : _path!.split(RegExp(r'[\\/]')).last;
    return Scaffold(
      appBar: AppBar(title: Text(l.storyPostTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            key: const Key('story-pick'),
            leading: const Icon(Icons.add_photo_alternate_outlined),
            title: Text(name ?? l.storyPick),
            onTap: _busy ? null : _pick,
          ),
          TextField(
            key: const Key('story-caption'),
            controller: _caption,
            maxLength: 200,
            decoration: InputDecoration(labelText: l.storyCaption),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<StoryAudience>(
            key: const Key('story-audience'),
            initialValue: _audience,
            decoration: InputDecoration(labelText: l.storyWhoSees),
            items: [
              DropdownMenuItem(
                value: StoryAudience.everyone,
                child: Text(l.storyAudEveryone),
              ),
              DropdownMenuItem(
                value: StoryAudience.contacts,
                child: Text(l.storyAudContacts),
              ),
              DropdownMenuItem(
                value: StoryAudience.closeFriends,
                child: Text(l.storyAudCloseFriends),
              ),
            ],
            onChanged: (v) => setState(() => _audience = v ?? _audience),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            key: const Key('story-period'),
            initialValue: _period,
            decoration: InputDecoration(labelText: l.storyDuration),
            items: [
              for (final h in [6, 12, 24, 48])
                DropdownMenuItem(value: h * 3600, child: Text(l.storyHours(h))),
            ],
            onChanged: (v) => setState(() => _period = v ?? _period),
          ),
          SwitchListTile(
            key: const Key('story-keep'),
            contentPadding: EdgeInsets.zero,
            title: Text(l.storyKeep),
            value: _keep,
            onChanged: (v) => setState(() => _keep = v),
          ),
          const SizedBox(height: 8),
          FilledButton(
            key: const Key('story-post'),
            onPressed: _path == null || _busy ? null : _post,
            child: _busy
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l.storyPost),
          ),
        ],
      ),
    );
  }
}
