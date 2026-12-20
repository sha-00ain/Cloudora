import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import 'chat_list_controller.dart';

/// Create, rename and delete the user's Telegram chat folders. Folders belong
/// to the Telegram account, so the official apps show the same ones.
class ManageFoldersPage extends StatefulWidget {
  const ManageFoldersPage({
    super.key,
    required this.gateway,
    required this.chats,
    this.controller,
  });

  /// Owns the folders kept on this device only; null hides that section.
  final ChatListController? controller;

  final ChatGateway gateway;

  /// Chats offered when a new folder is created.
  final List<ChatSummary> chats;

  @override
  State<ManageFoldersPage> createState() => _ManageFoldersPageState();
}

class _ManageFoldersPageState extends State<ManageFoldersPage> {
  late List<ChatFolder> _folders = widget.gateway.folders;
  StreamSubscription<ChatEvent>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.gateway.events.listen((e) {
      if (e is ChatFoldersChanged && mounted) {
        setState(() => _folders = e.folders);
      }
    });
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  Future<void> _run(Future<void> Function() body) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = AppLocalizations.of(context).chatActionFailed;
    try {
      await body();
      if (mounted) setState(() => _folders = widget.gateway.folders);
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  Future<String?> _askTitle(String initial) async {
    final l = AppLocalizations.of(context);
    final c = TextEditingController(text: initial);
    final r = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.folderName),
        content: TextField(
          key: const Key('folder-name-field'),
          controller: c,
          autofocus: true,
          maxLength: 12,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l.cancel),
          ),
          FilledButton(
            key: const Key('folder-name-save'),
            onPressed: () => Navigator.pop(context, c.text.trim()),
            child: Text(l.chatSave),
          ),
        ],
      ),
    );
    return r == null || r.isEmpty ? null : r;
  }

  Future<List<int>?> _pickChats() => showDialog<List<int>>(
    context: context,
    builder: (_) => _ChatChooser(chats: widget.chats),
  );

  Future<void> _create() async {
    final title = await _askTitle('');
    if (title == null || !mounted) return;
    final ids = await _pickChats();
    if (ids == null) return;
    await _run(() => widget.gateway.createFolder(title, ids));
  }

  Future<void> _createLocal() async {
    final c = widget.controller;
    if (c == null) return;
    final title = await _askTitle('');
    if (title == null || !mounted) return;
    final ids = await _pickChats();
    if (ids == null) return;
    c.createLocalFolder(title, ids);
    setState(() {});
  }

  Future<void> _delete(ChatFolder f) async {
    final l = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.folderDeleteTitle(f.title)),
        content: Text(l.folderDeleteBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            key: const Key('folder-delete-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.folderDelete),
          ),
        ],
      ),
    );
    if (ok == true) await _run(() => widget.gateway.deleteFolder(f.id));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l.foldersManage),
        actions: [
          if (widget.controller != null)
            IconButton(
              key: const Key('folder-create-local'),
              tooltip: l.folderCreateLocal,
              icon: const Icon(Icons.phone_android),
              onPressed: _createLocal,
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('folder-create'),
        onPressed: _create,
        icon: const Icon(Icons.create_new_folder_outlined),
        label: Text(l.folderCreate),
      ),
      body:
          _folders.isEmpty && (widget.controller?.localFolders.isEmpty ?? true)
          ? Center(child: Text(l.foldersEmpty))
          : ListView(
              children: [
                for (final f in _folders)
                  ListTile(
                    key: Key('manage-folder-${f.id}'),
                    leading: const Icon(Icons.folder_outlined),
                    title: Text(f.title),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: Key('folder-rename-${f.id}'),
                          tooltip: l.groupRename,
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () async {
                            final t = await _askTitle(f.title);
                            if (t != null) {
                              await _run(
                                () => widget.gateway.renameFolder(f.id, t),
                              );
                            }
                          },
                        ),
                        IconButton(
                          key: Key('folder-delete-${f.id}'),
                          tooltip: l.folderDelete,
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _delete(f),
                        ),
                      ],
                    ),
                  ),
                if (widget.controller case final c?
                    when c.localFolders.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Text(
                      l.foldersLocalHeader,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  for (final f in c.localFolders)
                    ListTile(
                      key: Key('manage-folder-${f.id}'),
                      leading: const Icon(Icons.phone_android),
                      title: Text(f.title),
                      subtitle: Text(l.foldersLocalCount(f.chatIds.length)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            key: Key('folder-rename-${f.id}'),
                            tooltip: l.groupRename,
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () async {
                              final t = await _askTitle(f.title);
                              if (t != null) {
                                c.renameLocalFolder(f.id, t);
                                setState(() {});
                              }
                            },
                          ),
                          IconButton(
                            key: Key('folder-delete-${f.id}'),
                            tooltip: l.folderDelete,
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () {
                              c.deleteLocalFolder(f.id);
                              setState(() {});
                            },
                          ),
                        ],
                      ),
                    ),
                ],
                const SizedBox(height: 80),
              ],
            ),
    );
  }
}

class _ChatChooser extends StatefulWidget {
  const _ChatChooser({required this.chats});

  final List<ChatSummary> chats;

  @override
  State<_ChatChooser> createState() => _ChatChooserState();
}

class _ChatChooserState extends State<_ChatChooser> {
  final _picked = <int>{};

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l.folderPickChats),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final c in widget.chats)
              CheckboxListTile(
                key: Key('folder-chat-${c.id}'),
                value: _picked.contains(c.id),
                title: Text(c.title),
                onChanged: (v) => setState(
                  () => v == true ? _picked.add(c.id) : _picked.remove(c.id),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          key: const Key('folder-chats-done'),
          onPressed: () => Navigator.pop(context, _picked.toList()),
          child: Text(l.folderCreate),
        ),
      ],
    );
  }
}
