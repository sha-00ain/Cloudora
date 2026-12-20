import 'package:flutter/material.dart';

import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';

/// Switches for what ordinary members of a group may do. Returns the new
/// permissions, or null when cancelled.
Future<MemberPermissions?> editMemberPermissions(
  BuildContext context,
  MemberPermissions current,
) => showDialog<MemberPermissions>(
  context: context,
  builder: (_) => _PermissionsDialog(current: current),
);

class _PermissionsDialog extends StatefulWidget {
  const _PermissionsDialog({required this.current});

  final MemberPermissions current;

  @override
  State<_PermissionsDialog> createState() => _PermissionsDialogState();
}

class _PermissionsDialogState extends State<_PermissionsDialog> {
  late MemberPermissions _p = widget.current;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    Widget row(
      String key,
      String label,
      bool value,
      MemberPermissions Function(bool) change,
    ) => SwitchListTile(
      key: Key(key),
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      value: value,
      onChanged: (v) => setState(() => _p = change(v)),
    );
    return AlertDialog(
      title: Text(l.permissionsTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            row(
              'perm-messages',
              l.permSendMessages,
              _p.sendMessages,
              (v) => _p.copyWith(sendMessages: v),
            ),
            row(
              'perm-media',
              l.permSendMedia,
              _p.sendMedia,
              (v) => _p.copyWith(sendMedia: v),
            ),
            row(
              'perm-polls',
              l.permSendPolls,
              _p.sendPolls,
              (v) => _p.copyWith(sendPolls: v),
            ),
            row(
              'perm-previews',
              l.permLinkPreviews,
              _p.addLinkPreviews,
              (v) => _p.copyWith(addLinkPreviews: v),
            ),
            row(
              'perm-invite',
              l.permInvite,
              _p.inviteUsers,
              (v) => _p.copyWith(inviteUsers: v),
            ),
            row(
              'perm-pin',
              l.permPin,
              _p.pinMessages,
              (v) => _p.copyWith(pinMessages: v),
            ),
            row(
              'perm-info',
              l.permChangeInfo,
              _p.changeInfo,
              (v) => _p.copyWith(changeInfo: v),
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
          key: const Key('perm-save'),
          onPressed: () => Navigator.pop(context, _p),
          child: Text(l.chatSave),
        ),
      ],
    );
  }
}
