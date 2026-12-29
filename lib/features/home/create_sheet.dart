import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../l10n/app_localizations.dart';
import '../gallery/gallery_host.dart';

/// "+" menu: things that make something new in Cloudora.
Future<void> showCreateSheet(BuildContext context) {
  final l = AppLocalizations.of(context);
  final scope = AppScope.of(context);
  final bundle = GalleryHost.maybeOf(context);
  final messenger = ScaffoldMessenger.of(context);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              l.createNew,
              style: Theme.of(ctx).textTheme.titleMedium,
            ),
          ),
          ListTile(
            key: const Key('create-upload'),
            leading: const Icon(Icons.upload_file_outlined),
            title: Text(l.createUpload),
            enabled: bundle != null,
            onTap: () {
              Navigator.pop(ctx);
              unawaited(bundle?.drive.pickAndUpload());
            },
          ),
          ListTile(
            key: const Key('create-folder'),
            leading: const Icon(Icons.create_new_folder_outlined),
            title: Text(l.createFolder),
            enabled: bundle != null,
            onTap: () async {
              Navigator.pop(ctx);
              final name = await _askName(context, l);
              if (name != null && name.isNotEmpty) {
                await bundle?.drive.createFolder(name);
              }
            },
          ),
          ListTile(
            key: const Key('create-backup-now'),
            leading: const Icon(Icons.cloud_upload_outlined),
            title: Text(l.galleryBackUpNow),
            enabled: bundle != null && scope.mediaScanner != null,
            onTap: () async {
              Navigator.pop(ctx);
              final n = await bundle?.controller.backUpAllNew() ?? 0;
              messenger.showSnackBar(
                SnackBar(content: Text(l.galleryQueued(n))),
              );
            },
          ),
        ],
      ),
    ),
  );
}

Future<String?> _askName(BuildContext context, AppLocalizations l) async {
  final c = TextEditingController();
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l.createFolder),
      content: TextField(
        key: const Key('create-folder-name'),
        controller: c,
        autofocus: true,
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.cancel)),
        FilledButton(
          key: const Key('create-folder-ok'),
          onPressed: () => Navigator.pop(ctx, c.text.trim()),
          child: Text(l.createFolder),
        ),
      ],
    ),
  );
  return r;
}
