import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../domain/sharing/share_models.dart';
import '../../l10n/app_localizations.dart';
import 'files_controller.dart';

/// Picks the files/folders' recipients, sends, and reports the result.
/// Used by the file list, folders, batch selection and the viewer.
Future<void> shareFlow(
  BuildContext context,
  FilesController controller, {
  List<String> fileIds = const [],
  List<String> folderIds = const [],
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final l = AppLocalizations.of(context);
  final targets = await showDialog<List<ShareTarget>>(
    context: context,
    builder: (context) => _ShareDialog(controller: controller),
  );
  if (targets == null || targets.isEmpty) return;
  messenger.showSnackBar(SnackBar(content: Text(l.shareSending)));
  final out = await controller.share(
    fileIds: fileIds,
    folderIds: folderIds,
    targets: targets,
  );
  messenger.hideCurrentSnackBar();
  final String text;
  if (out == null) {
    text = l.shareFailed;
  } else if (out.nothingToShare) {
    text = l.shareNothing;
  } else if (out.failedTo.isEmpty) {
    text = l.shareDone(out.files, out.deliveredTo.length);
  } else {
    text = l.sharePartial(
      out.deliveredTo.length,
      out.failedTo.map((t) => t.title).join(', '),
    );
  }
  messenger.showSnackBar(SnackBar(content: Text(text)));
}

class _ShareDialog extends StatefulWidget {
  const _ShareDialog({required this.controller});

  final FilesController controller;

  @override
  State<_ShareDialog> createState() => _ShareDialogState();
}

class _ShareDialogState extends State<_ShareDialog> {
  List<ShareTarget>? _all;
  bool _failed = false;
  String _query = '';
  final _chosen = <int>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _all = null;
      _failed = false;
    });
    try {
      final list = await widget.controller.shareTargets();
      if (mounted) setState(() => _all = list);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  IconData _icon(ShareKind k) => switch (k) {
    ShareKind.person => Icons.person_outline,
    ShareKind.group => Icons.group_outlined,
    ShareKind.savedMessages => Icons.bookmark_outline,
  };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final all = _all;
    final shown = all == null
        ? const <ShareTarget>[]
        : [
            for (final t in all)
              if (t.title.toLowerCase().contains(_query.toLowerCase())) t,
          ];
    Widget body;
    if (_failed) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l.shareLoadFailed),
            TextButton(onPressed: _load, child: Text(l.retryLabel)),
          ],
        ),
      );
    } else if (all == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (shown.isEmpty) {
      body = Center(child: Text(l.shareNoChats));
    } else {
      body = ListView(
        children: [
          for (final t in shown)
            CheckboxListTile(
              key: Key('share-${t.chatId}'),
              value: _chosen.contains(t.chatId),
              secondary: Icon(_icon(t.kind)),
              title: Text(
                t.kind == ShareKind.savedMessages
                    ? l.shareSavedMessages
                    : t.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onChanged: (v) => setState(() {
                if (v ?? false) {
                  _chosen.add(t.chatId);
                } else {
                  _chosen.remove(t.chatId);
                }
              }),
            ),
        ],
      );
    }
    return AlertDialog(
      title: Text(l.shareTitle),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const Key('share-search'),
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search),
                hintText: l.shareSearchHint,
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: Gaps.xs),
            Expanded(child: body),
            Text(l.shareHint, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.cancel),
        ),
        FilledButton(
          key: const Key('share-send'),
          onPressed: _chosen.isEmpty
              ? null
              : () => Navigator.of(context).pop([
                  for (final t in all ?? const <ShareTarget>[])
                    if (_chosen.contains(t.chatId)) t,
                ]),
          child: Text(l.shareSend(_chosen.length)),
        ),
      ],
    );
  }
}
