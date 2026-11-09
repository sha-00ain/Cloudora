import 'package:flutter/foundation.dart';

import '../../domain/profile/profile_gateway.dart';

/// Loads and edits the user's own Telegram profile.
class ProfileController extends ChangeNotifier {
  ProfileController(this._gateway, {this.onChanged});

  final ProfileGateway _gateway;

  /// Called after something changed, so other screens can refresh.
  final Future<void> Function()? onChanged;

  ProfileDetails details = const ProfileDetails();
  bool loading = true;
  bool loadFailed = false;
  bool saving = false;
  bool _disposed = false;

  Future<void> load() async {
    loading = true;
    loadFailed = false;
    _notify();
    try {
      details = await _gateway.load();
    } on Object {
      loadFailed = true;
    }
    loading = false;
    _notify();
  }

  /// Applies the fields that changed, in a fixed order, and stops at the
  /// first one Telegram refuses (earlier ones stay saved). Returns the
  /// problem, or `null` when everything was saved.
  Future<ProfileError?> save({
    required String firstName,
    required String lastName,
    required String bio,
    required String username,
  }) async {
    saving = true;
    _notify();
    ProfileError? problem;
    try {
      final d = details;
      if (firstName.trim() != d.firstName || lastName.trim() != d.lastName) {
        await _gateway.setName(firstName.trim(), lastName.trim());
      }
      if (bio.trim() != d.bio) await _gateway.setBio(bio.trim());
      final u = username.trim().replaceFirst(RegExp(r'^@'), '');
      if (u != d.username) await _gateway.setUsername(u);
    } on ProfileException catch (e) {
      problem = e.kind;
    } on Object {
      problem = ProfileError.unknown;
    }
    await _afterChange();
    saving = false;
    _notify();
    return problem;
  }

  Future<ProfileError?> changePhoto(String path) async {
    saving = true;
    _notify();
    ProfileError? problem;
    try {
      await _gateway.setPhoto(path);
    } on ProfileException catch (e) {
      problem = e.kind;
    } on Object {
      problem = ProfileError.unknown;
    }
    await _afterChange();
    saving = false;
    _notify();
    return problem;
  }

  Future<void> _afterChange() async {
    try {
      details = await _gateway.load();
    } on Object {
      // keep what we had
    }
    try {
      await onChanged?.call();
    } on Object {
      // best effort
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
