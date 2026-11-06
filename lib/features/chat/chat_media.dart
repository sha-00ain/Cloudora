import 'dart:io';

import 'package:flutter/material.dart';

import '../../data/io/external_opener.dart';
import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import '../files/media_viewers.dart';
import 'chat_labels.dart';

/// A round chat picture, or the initials when there is none.
class ChatAvatar extends StatefulWidget {
  const ChatAvatar({
    required this.gateway,
    required this.title,
    required this.fileId,
    this.radius = 22,
    super.key,
  });

  final ChatGateway gateway;
  final String title;
  final int? fileId;
  final double radius;

  @override
  State<ChatAvatar> createState() => _ChatAvatarState();
}

class _ChatAvatarState extends State<ChatAvatar> {
  Future<String?>? _path;

  @override
  void initState() {
    super.initState();
    final id = widget.fileId;
    _path = id == null ? null : widget.gateway.localPath(id);
  }

  @override
  Widget build(BuildContext context) {
    final initials = CircleAvatar(
      radius: widget.radius,
      child: Text(initialsOf(widget.title)),
    );
    final future = _path;
    if (future == null) return initials;
    return FutureBuilder<String?>(
      future: future,
      builder: (context, snap) {
        final path = snap.data;
        if (path == null) return initials;
        return CircleAvatar(
          radius: widget.radius,
          backgroundImage: FileImage(File(path)),
        );
      },
    );
  }
}

/// A picture inside a bubble (photo or video thumbnail).
class ChatImage extends StatefulWidget {
  const ChatImage({required this.gateway, required this.attachment, super.key});

  final ChatGateway gateway;
  final ChatAttachment attachment;

  @override
  State<ChatImage> createState() => _ChatImageState();
}

class _ChatImageState extends State<ChatImage> {
  late final Future<String?> _path = widget.gateway.localPath(
    widget.attachment.previewFileId ?? widget.attachment.fileId,
  );

  @override
  Widget build(BuildContext context) {
    final a = widget.attachment;
    final ratio = a.width > 0 && a.height > 0 ? a.width / a.height : 4 / 3;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 280, maxHeight: 320),
      child: AspectRatio(
        aspectRatio: ratio.clamp(0.5, 2.0).toDouble(),
        child: FutureBuilder<String?>(
          future: _path,
          builder: (context, snap) {
            final path = snap.data;
            if (path == null) {
              return ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Center(
                  child: snap.connectionState == ConnectionState.done
                      ? const Icon(Icons.broken_image_outlined)
                      : const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                ),
              );
            }
            return Image.file(File(path), fit: BoxFit.cover);
          },
        ),
      ),
    );
  }
}

/// Opens an attachment: photos and videos/audio in the app, other files with
/// the system's default app. The file is downloaded first (with a progress
/// indicator); streaming is a Drive feature only.
Future<void> openAttachment(
  BuildContext context,
  ChatGateway gateway,
  ChatMessage m,
) async {
  final a = m.attachment;
  if (a == null) return;
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final l = AppLocalizations.of(context);
  messenger.showSnackBar(SnackBar(content: Text(l.chatDownloading)));
  final path = await gateway.localPath(a.fileId);
  messenger.hideCurrentSnackBar();
  if (path == null) {
    messenger.showSnackBar(SnackBar(content: Text(l.noticePreviewFailed)));
    return;
  }
  switch (m.kind) {
    case MessageKind.photo:
      await navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            backgroundColor: Colors.black,
            appBar: AppBar(title: Text(a.name)),
            body: InteractiveViewer(
              child: Center(child: Image.file(File(path))),
            ),
          ),
        ),
      );
    case MessageKind.video:
    case MessageKind.audio:
    case MessageKind.voice:
      await navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text(a.name)),
            body: MediaViewer(source: path, audio: m.kind != MessageKind.video),
          ),
        ),
      );
    default:
      final ok = await openWithSystem(path);
      if (!ok) {
        messenger.showSnackBar(SnackBar(content: Text(l.previewNoApp)));
      }
  }
}
