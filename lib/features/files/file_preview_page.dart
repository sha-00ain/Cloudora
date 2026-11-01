import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../core/format_bytes.dart';
import '../../domain/index/index_models.dart';
import '../../domain/preview/file_preview_service.dart';
import '../../l10n/app_localizations.dart';
import 'files_controller.dart';

/// Full-screen preview. Images and small text files are fetched into
/// Telegram's cache, shown, and released again on close.
class FilePreviewPage extends StatefulWidget {
  const FilePreviewPage({
    required this.controller,
    required this.file,
    super.key,
  });

  final FilesController controller;
  final FileRecord file;

  @override
  State<FilePreviewPage> createState() => _FilePreviewPageState();
}

class _FilePreviewPageState extends State<FilePreviewPage> {
  FilePreview? _preview;
  bool _failed = false;
  bool _disposed = false;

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
      body = Center(child: Text(l.noticePreviewFailed));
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
        PreviewKind.tooLarge => _Info(text: l.previewTooLarge),
        PreviewKind.unsupported => _Info(text: l.previewUnsupported),
      };
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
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
