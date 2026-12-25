import 'dart:convert';

import 'package:flutter/foundation.dart';

/// One Telegram account known to this installation.
@immutable
final class AccountEntry {
  const AccountEntry({
    required this.id,
    this.label = '',
    this.phone,
    this.authorized = false,
    this.unread = 0,
  });

  factory AccountEntry.fromJson(Map<String, dynamic> j) => AccountEntry(
    id: j['id'] as String,
    label: (j['label'] as String?) ?? '',
    phone: j['phone'] as String?,
    authorized: j['authorized'] == true,
    unread: (j['unread'] as int?) ?? 0,
  );

  /// Stable folder key. `main` is the account that existed before
  /// multi-account support, so its data needs no migration.
  final String id;

  /// Display name as Telegram has it (empty until the first sign-in).
  final String label;
  final String? phone;

  /// True once this account has signed in at least once.
  final bool authorized;

  /// Unread chats count as last seen while this account was open (only the
  /// active account is connected, so other accounts show their last value).
  final int unread;

  AccountEntry copyWith({
    String? label,
    String? phone,
    bool? authorized,
    int? unread,
  }) => AccountEntry(
    id: id,
    label: label ?? this.label,
    phone: phone ?? this.phone,
    authorized: authorized ?? this.authorized,
    unread: unread ?? this.unread,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'label': label,
    'phone': phone,
    'authorized': authorized,
    'unread': unread,
  };
}

/// Persists the account list (a small JSON document).
abstract interface class AccountStore {
  Future<String?> read();
  Future<void> write(String json);
}

/// Keeps the list of accounts and which one is active. Only the active
/// account has a running Telegram client; switching closes it and opens the
/// other one (see docs/ACCOUNTS.md).
class AccountsController extends ChangeNotifier {
  AccountsController({
    required AccountStore store,
    required Future<void> Function(String id) wipe,
    int Function()? clockMillis,
  }) : _store = store,
       _wipe = wipe,
       _clock = clockMillis ?? (() => DateTime.now().millisecondsSinceEpoch);

  static const String mainId = 'main';
  static const int maxAccounts = 10;

  final AccountStore _store;
  final Future<void> Function(String id) _wipe;
  final int Function() _clock;

  List<AccountEntry> _accounts = const [
    AccountEntry(id: mainId, authorized: true),
  ];
  String _activeId = mainId;
  String? _returnTo;

  List<AccountEntry> get accounts => List.unmodifiable(_accounts);
  String get activeId => _activeId;

  AccountEntry get active => _accounts.firstWhere(
    (a) => a.id == _activeId,
    orElse: () => _accounts.first,
  );

  bool get canAdd => _accounts.length < maxAccounts;

  /// True while a new account is being signed in (it has not authorized yet
  /// and another account exists to go back to).
  bool get isAddingNew => !active.authorized && _accounts.length > 1;

  Future<void> load() async {
    try {
      final raw = await _store.read();
      if (raw != null && raw.isNotEmpty) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        final list = [
          for (final a in (j['accounts'] as List<dynamic>? ?? const []))
            AccountEntry.fromJson(a as Map<String, dynamic>),
        ];
        if (list.isNotEmpty) {
          _accounts = list;
          final active = j['active'] as String?;
          _activeId = list.any((a) => a.id == active) ? active! : list.first.id;
        }
      }
    } on Object {
      // A damaged file falls back to the single default account.
    }
    // An "add account" that was never finished must not linger.
    final stale = [
      for (final a in _accounts)
        if (!a.authorized && a.id != _activeId) a,
    ];
    if (stale.isNotEmpty) {
      _accounts = [
        for (final a in _accounts)
          if (!stale.contains(a)) a,
      ];
      for (final a in stale) {
        await _safeWipe(a.id);
      }
      await _save();
    }
    notifyListeners();
  }

  Future<void> switchTo(String id) async {
    if (id == _activeId || !_accounts.any((a) => a.id == id)) return;
    // Leaving an unfinished new account discards it.
    if (!active.authorized && _accounts.length > 1) {
      await _discard(_activeId);
    }
    _activeId = id;
    await _save();
    notifyListeners();
  }

  /// Starts signing in a new account. Returns the new id, or `null` when the
  /// limit is reached.
  Future<String?> addAccount() async {
    if (!canAdd) return null;
    final id = 'a${_clock()}';
    _returnTo = _activeId;
    _accounts = [..._accounts, AccountEntry(id: id)];
    _activeId = id;
    await _save();
    notifyListeners();
    return id;
  }

  /// Abandons the account being added and returns to the previous one.
  Future<void> cancelAdd() async {
    if (!isAddingNew) return;
    final leaving = _activeId;
    final back = _accounts.firstWhere(
      (a) => a.id == _returnTo && a.id != leaving,
      orElse: () => _accounts.firstWhere((a) => a.id != leaving),
    );
    await _discard(leaving);
    _activeId = back.id;
    await _save();
    notifyListeners();
  }

  /// Set when a just-added account turned out to be one already in the list.
  /// The UI reads it once with [takeDuplicateNotice].
  bool _duplicate = false;

  bool takeDuplicateNotice() {
    final d = _duplicate;
    _duplicate = false;
    return d;
  }

  /// Records the signed-in account's name/number for the switcher. When the
  /// number already belongs to another account the new entry is dropped and
  /// the existing one becomes active again (no account is added twice).
  /// Stores the active account's unread count for the account list.
  Future<void> rememberUnread(int count) async {
    final a = active;
    if (a.unread == count || !a.authorized) return;
    _accounts = [
      for (final e in _accounts)
        if (e.id == a.id) e.copyWith(unread: count) else e,
    ];
    await _save();
    notifyListeners();
  }

  Future<void> rememberActive({required String label, String? phone}) async {
    final a = active;
    if (phone != null && phone.isNotEmpty) {
      final twin = _accounts.where(
        (e) => e.id != a.id && e.authorized && e.phone == phone,
      );
      if (twin.isNotEmpty) {
        final keep = twin.first.id;
        await _discard(a.id);
        _activeId = keep;
        _duplicate = true;
        await _save();
        notifyListeners();
        return;
      }
    }
    if (a.authorized && a.label == label && a.phone == phone) return;
    _accounts = [
      for (final e in _accounts)
        if (e.id == a.id)
          e.copyWith(label: label, phone: phone, authorized: true)
        else
          e,
    ];
    await _save();
    notifyListeners();
  }

  /// Called after the active account signed out (its local data is already
  /// removed). With other accounts present it is dropped from the list and
  /// the next one becomes active; otherwise it stays as a fresh sign-in.
  /// Returns true when the active account changed.
  Future<bool> accountSignedOut() async {
    final gone = _activeId;
    final others = _accounts.where((a) => a.id != gone).toList();
    if (others.isEmpty) {
      _accounts = [
        for (final e in _accounts)
          if (e.id == gone) AccountEntry(id: gone) else e,
      ];
      await _save();
      notifyListeners();
      return false;
    }
    _accounts = others;
    _activeId = others.first.id;
    await _save();
    notifyListeners();
    return true;
  }

  /// Removes an account that is not the active one: its local data is wiped.
  /// (The active account is removed by signing out.)
  Future<void> removeInactive(String id) async {
    if (id == _activeId || _accounts.length < 2) return;
    await _discard(id);
    await _save();
    notifyListeners();
  }

  Future<void> _discard(String id) async {
    _accounts = [
      for (final a in _accounts)
        if (a.id != id) a,
    ];
    await _safeWipe(id);
  }

  Future<void> _safeWipe(String id) async {
    try {
      await _wipe(id);
    } on Object {
      // Leftover files are harmless; they are never read again.
    }
  }

  Future<void> _save() => _store.write(
    jsonEncode(<String, dynamic>{
      'active': _activeId,
      'accounts': [for (final a in _accounts) a.toJson()],
    }),
  );
}
