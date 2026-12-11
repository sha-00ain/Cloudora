import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../core/format_bytes.dart';
import '../../data/io/external_opener.dart';
import '../../domain/index/index_models.dart';
import '../../domain/preview/file_preview_service.dart';
import '../../l10n/app_localizations.dart';
import 'files_controller.dart';
import 'media_viewers.dart';
import 'share_dialog.dart';

/// Full-screen preview. Images and small text files are fetched into
/// Telegram's cache, shown, and released again on close.
class FilePreviewPage extends StatefulWidget {
  const FilePreviewPage({
    required this.controller,
    required this.file,
    this.opener = openWithSystem,
    this.siblings = const [],
    this.index = 0,
    super.key,
  });

  /// Other previewable files of the same view, for Previous / Next.
  final List<FileRecord> siblings;
  final int index;

  final ExternalOpener opener;

  final FilesController controller;
  final FileRecord file;

  @override
  State<FilePreviewPage> createState() => _FilePreviewPageState();
}

class _FilePreviewPageState extends State<FilePreviewPage> {
  FilePreview? _preview;
  bool _failed = false;
  bool _disposed = false;
  bool _noApp = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await widget.controller.openPreview(widget.file);
    if (_disposed) {
      await p?.release();
      return;
    }
    setState(() {
      _preview = p;
      _failed = p == null;
    });
    if (p != null && p.kind == PreviewKind.external) await _openExternal();
  }

  Future<void> _openExternal() async {
    final path = _preview?.path;
    if (path == null) return;
    final ok = await widget.opener(path);
    if (!mounted) return;
    setState(() => _noApp = !ok);
  }

  bool get _hasSiblings => widget.siblings.length > 1;

  void _step(int delta) {
    if (!_hasSiblings) return;
    final n = widget.siblings.length;
    final next = (widget.index + delta) % n;
    final target = widget.siblings[next < 0 ? next + n : next];
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (context) => FilePreviewPage(
          controller: widget.controller,
          file: target,
          opener: widget.opener,
          siblings: widget.siblings,
          index: next < 0 ? next + n : next,
        ),
      ),
    );
  }

  void _showInfo() {
    final l = AppLocalizations.of(context);
    final f = widget.file;
    final rows = <(String, String)>[
      (l.infoName, f.name),
      (l.infoSize, formatBytes(f.size)),
      (l.infoType, f.mimeType.isEmpty ? '—' : f.mimeType),
      (l.infoAdded, f.createdAt.toLocal().toString().split('.').first),
    ];
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.infoTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: Gaps.xs),
                child: SelectableText.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${r.$1}: ',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      TextSpan(text: r.$2),
                    ],
                  ),
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.closeLabel),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _preview?.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final f = widget.file;
    final p = _preview;
    Widget body;
    if (_failed) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(Gaps.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l.noticePreviewFailed, textAlign: TextAlign.center),
              if (widget.controller.previewError != null) ...[
                const SizedBox(height: Gaps.sm),
                SelectableText(
                  widget.controller.previewError!,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      );
    } else if (p == null) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: Gaps.sm),
            Text(l.previewLoading),
          ],
        ),
      );
    } else {
      body = switch (p.kind) {
        PreviewKind.image => InteractiveViewer(
          child: Center(
            child: Image.file(
              File(p.path!),
              errorBuilder: (context, error, stack) =>
                  Text(l.noticePreviewFailed),
            ),
          ),
        ),
        PreviewKind.text => SingleChildScrollView(
          padding: const EdgeInsets.all(Gaps.md),
          child: SelectableText(
            p.text ?? '',
            style: const TextStyle(fontFamily: 'monospace'),
          ),
        ),
        PreviewKind.video => MediaViewer(
          source: p.streamUrl ?? p.path!,
          audio: false,
        ),
        PreviewKind.audio => MediaViewer(
          source: p.streamUrl ?? p.path!,
          audio: true,
        ),
        PreviewKind.pdf => PdfPane(path: p.path!),
        PreviewKind.external => _ExternalView(
          file: f,
          noApp: _noApp,
          onOpen: _openExternal,
        ),
        PreviewKind.tooLarge => _Info(text: l.previewTooLarge),
        PreviewKind.unsupported => _Info(text: l.previewUnsupported),
      };
    }
    final scaffold = Scaffold(
      appBar: AppBar(
        title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (_hasSiblings) ...[
            IconButton(
              key: const Key('preview-prev'),
              tooltip: l.previousLabel,
              icon: const Icon(Icons.chevron_left),
              onPressed: () => _step(-1),
            ),
            IconButton(
              key: const Key('preview-next'),
              tooltip: l.nextLabel,
              icon: const Icon(Icons.chevron_right),
              onPressed: () => _step(1),
            ),
          ],
          if (widget.controller.canShare && f.state == FileState.present)
            IconButton(
              key: const Key('preview-share'),
              tooltip: l.shareLabel,
              icon: const Icon(Icons.share_outlined),
              onPressed: () =>
                  shareFlow(context, widget.controller, fileIds: [f.id]),
            ),
          IconButton(
            tooltip: l.infoTitle,
            icon: const Icon(Icons.info_outline),
            onPressed: _showInfo,
          ),
          IconButton(
            tooltip: l.downloadLabel,
            icon: const Icon(Icons.download_outlined),
            onPressed: f.state == FileState.missing
                ? null
                : () => widget.controller.download(f),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: body),
          Padding(
            padding: const EdgeInsets.all(Gaps.sm),
            child: Text(formatBytes(f.size)),
          ),
        ],
      ),
    );
    if (!_hasSiblings) return scaffold;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.pageUp): () => _step(-1),
        const SingleActivator(LogicalKeyboardKey.pageDown): () => _step(1),
      },
      child: Focus(autofocus: true, child: scaffold),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Gaps.lg),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}

class _ExternalView extends StatelessWidget {
  const _ExternalView({
    required this.file,
    required this.noApp,
    required this.onOpen,
  });

  final FileRecord file;
  final bool noApp;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Gaps.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.open_in_new, size: 56),
            const SizedBox(height: Gaps.sm),
            Text(
              noApp ? l.previewNoApp : l.previewExternalHint,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: Gaps.md),
            FilledButton.icon(
              key: const Key('preview-open'),
              onPressed: onOpen,
              icon: const Icon(Icons.open_in_new),
              label: Text(l.previewOpenLabel),
            ),
          ],
        ),
      ),
    );
  }
}
