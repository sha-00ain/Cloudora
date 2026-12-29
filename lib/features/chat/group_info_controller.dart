import 'package:flutter/foundation.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';

enum GroupInfoStatus { loading, ready, error }

enum GroupInfoNotice { actionFailed }

/// State of the info page of one group or channel. Pure Dart.
class GroupInfoController extends ChangeNotifier {
  GroupInfoController(this.gateway, this.chat);

  final ChatGateway gateway;
  final ChatSummary chat;

  GroupInfoStatus status = GroupInfoStatus.loading;
  ChatDetails? details;
  List<ChatMember> members = const [];
  GroupInfoNotice? notice;
  String _query = '';
  var _disposed = false;

  /// Slow-mode delays Telegram accepts, in seconds (0 = off).
  static const slowModeSteps = [0, 10, 30, 60, 300, 900, 3600];

  Future<void> load() async {
    status = GroupInfoStatus.loading;
    _changed();
    try {
      details = await gateway.details(chat.id);
      // Channels hide their member list from non-admins; that must not stop
      // the rest of the page from showing.
      try {
        members = await gateway.members(chat.id, query: _query);
      } on Object {
        members = const [];
      }
      status = GroupInfoStatus.ready;
    } on Object {
      status = GroupInfoStatus.error;
    }
    _changed();
  }

  Future<void> search(String query) async {
    _query = query.trim();
    try {
      members = await gateway.members(chat.id, query: _query);
    } on Object {
      notice = GroupInfoNotice.actionFailed;
    }
    _changed();
  }

  Future<bool> _act(Future<void> Function() body) async {
    try {
      await body();
      return true;
    } on Object {
      notice = GroupInfoNotice.actionFailed;
      _changed();
      return false;
    }
  }

  Future<bool> rename(String title) async {
    final t = title.trim();
    if (t.isEmpty || details == null || !details!.rights.canEditInfo) {
      return false;
    }
    final ok = await _act(() => gateway.setTitle(chat.id, t));
    if (ok) await load();
    return ok;
  }

  Future<bool> setDescription(String text) async {
    if (details == null || !details!.rights.canEditInfo) return false;
    final ok = await _act(() => gateway.setDescription(chat.id, text.trim()));
    if (ok) await load();
    return ok;
  }

  Future<bool> remove(ChatMember m, {bool ban = false}) async {
    if (details == null || !details!.rights.canRestrict) return false;
    if (m.role == MemberRole.owner || m.role == MemberRole.admin) return false;
    final ok = await _act(
      () => gateway.removeMember(chat.id, m.userId, ban: ban),
    );
    if (ok) {
      members = [
        for (final x in members)
          if (x.userId != m.userId) x,
      ];
      _changed();
    }
    return ok;
  }

  /// Makes a member an admin (or takes admin rights away). Owners cannot be changed.
  Future<bool> setAdmin(ChatMember m, {required bool admin}) async {
    if (details == null || !details!.rights.canPromote) return false;
    if (m.role == MemberRole.owner) return false;
    if (admin && m.role == MemberRole.admin) return false;
    if (!admin && m.role != MemberRole.admin) return false;
    final ok = await _act(
      () => gateway.setAdmin(chat.id, m.userId, admin: admin),
    );
    if (ok) {
      members = [
        for (final x in members)
          if (x.userId == m.userId)
            ChatMember(
              userId: x.userId,
              name: x.name,
              role: admin ? MemberRole.admin : MemberRole.member,
              avatarFileId: x.avatarFileId,
            )
          else
            x,
      ];
      _changed();
    }
    return ok;
  }

  /// The admin rights of [m], or null when they cannot be read.
  Future<AdminRights?> adminRightsOf(ChatMember m) async {
    try {
      return await gateway.adminRights(chat.id, m.userId);
    } on Object {
      return null;
    }
  }

  /// Saves new rights for an administrator.
  Future<bool> saveAdminRights(ChatMember m, AdminRights rights) {
    if (details == null ||
        !details!.rights.canPromote ||
        m.role != MemberRole.admin) {
      return Future.value(false);
    }
    return _act(() => gateway.setAdminRights(chat.id, m.userId, rights));
  }

  Future<bool> setProtectedContent(bool on) async {
    if (details == null || !details!.canToggleProtected) return false;
    final ok = await _act(() => gateway.setProtectedContent(chat.id, on));
    if (ok) await load();
    return ok;
  }

  Future<bool> setSlowMode(int seconds) async {
    if (details == null || !details!.rights.canRestrict) return false;
    if (!slowModeSteps.contains(seconds)) return false;
    final ok = await _act(() => gateway.setSlowMode(chat.id, seconds));
    if (ok) await load();
    return ok;
  }

  /// Reads the members' default permissions; null when unreadable.
  Future<MemberPermissions?> permissions() async {
    if (details == null || !details!.rights.canRestrict) return null;
    try {
      return await gateway.memberPermissions(chat.id);
    } on Object {
      notice = GroupInfoNotice.actionFailed;
      _changed();
      return null;
    }
  }

  Future<bool> savePermissions(MemberPermissions p) async {
    if (details == null || !details!.rights.canRestrict) return false;
    return _act(() => gateway.setMemberPermissions(chat.id, p));
  }

  /// A fresh invite link, or null when it could not be made.
  Future<String?> inviteLink() async {
    if (details == null || !details!.rights.canInvite) return null;
    try {
      return await gateway.createInviteLink(chat.id);
    } on Object {
      notice = GroupInfoNotice.actionFailed;
      _changed();
      return null;
    }
  }

  Future<bool> leave() => _act(() => gateway.leave(chat.id));

  void clearNotice() => notice = null;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
