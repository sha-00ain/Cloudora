import 'package:flutter/material.dart';

import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';

/// Switches for what one administrator may do. Returns the new rights, or null
/// when cancelled.
Future<AdminRights?> editAdminRights(
  BuildContext context,
  AdminRights current,
) => showDialog<AdminRights>(
  context: context,
  builder: (_) => _AdminRightsDialog(current: current),
);

class _AdminRightsDialog extends StatefulWidget {
  const _AdminRightsDialog({required this.current});

  final AdminRights current;

  @override
  State<_AdminRightsDialog> createState() => _AdminRightsDialogState();
}

class _AdminRightsDialogState extends State<_AdminRightsDialog> {
  late AdminRights _r = widget.current;
  late final TextEditingController _title = TextEditingController(
    text: widget.current.title,
  );

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    Widget row(
      String key,
      String label,
      bool value,
      AdminRights Function(bool) change,
    ) => SwitchListTile(
      key: Key(key),
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      value: value,
      onChanged: (v) => setState(() => _r = change(v)),
    );
    return AlertDialog(
      title: Text(l.adminRightsTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('admin-title'),
              controller: _title,
              maxLength: 16,
              decoration: InputDecoration(labelText: l.adminCustomTitle),
            ),
            row(
              'admin-info',
              l.permChangeInfo,
              _r.changeInfo,
              (v) => _r.copyWith(changeInfo: v),
            ),
            row(
              'admin-delete',
              l.adminDeleteMessages,
              _r.deleteMessages,
              (v) => _r.copyWith(deleteMessages: v),
            ),
            row(
              'admin-invite',
              l.permInvite,
              _r.inviteUsers,
              (v) => _r.copyWith(inviteUsers: v),
            ),
            row(
              'admin-restrict',
              l.adminRestrictMembers,
              _r.restrictMembers,
              (v) => _r.copyWith(restrictMembers: v),
            ),
            row(
              'admin-pin',
              l.permPin,
              _r.pinMessages,
              (v) => _r.copyWith(pinMessages: v),
            ),
            row(
              'admin-video',
              l.adminManageVideoChats,
              _r.manageVideoChats,
              (v) => _r.copyWith(manageVideoChats: v),
            ),
            row(
              'admin-promote',
              l.adminAddAdmins,
              _r.promoteMembers,
              (v) => _r.copyWith(promoteMembers: v),
            ),
            row(
              'admin-anonymous',
              l.adminAnonymous,
              _r.anonymous,
              (v) => _r.copyWith(anonymous: v),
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
          key: const Key('admin-save'),
          onPressed: () =>
              Navigator.pop(context, _r.copyWith(title: _title.text.trim())),
          child: Text(l.chatSave),
        ),
      ],
    );
  }
}
