import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/auth/auth_gateway.dart';
import '../../domain/auth/auth_state.dart';

/// Presentation-side controller for authentication. Guards against duplicate
/// submissions and turns gateway failures into a displayable [error].
class AuthController extends ChangeNotifier {
  AuthController(this._gateway) {
    _state = _gateway.state;
    _connection = _gateway.connection;
    _stateSub = _gateway.states.listen(_onState);
    _connectionSub = _gateway.connectionChanges.listen((c) {
      _connection = c;
      notifyListeners();
    });
  }

  final AuthGateway _gateway;
  StreamSubscription<AuthState>? _stateSub;
  StreamSubscription<ConnectionStatus>? _connectionSub;

  late AuthState _state;
  late ConnectionStatus _connection;
  var _busy = false;
  AuthFailure? _error;
  LogoutResult? _lastLogout;
  var _disposed = false;

  AuthState get state => _state;
  ConnectionStatus get connection => _connection;

  /// True while a request is in flight; the UI disables inputs.
  bool get busy => _busy;

  /// Last failure for the current step, or null.
  AuthFailure? get error => _error;

  /// Result of the most recent sign-out, shown once by the UI.
  LogoutResult? takeLogoutResult() {
    final r = _lastLogout;
    _lastLogout = null;
    return r;
  }

  Future<void> start() => _run(_gateway.initialize);

  Future<void> submitPhone(String e164) =>
      _run(() => _gateway.submitPhoneNumber(e164));

  Future<void> submitCode(String code) =>
      _run(() => _gateway.submitCode(code));

  Future<void> submitPassword(String password) =>
      _run(() => _gateway.submitPassword(password));

  Future<void> resendCode() => _run(_gateway.resendCode);

  Future<void> requestQrLogin() => _run(_gateway.requestQrLogin);

  Future<void> submitEmailAddress(String email) =>
      _run(() => _gateway.submitEmailAddress(email));

  Future<void> submitEmailCode(String code) =>
      _run(() => _gateway.submitEmailCode(code));

  Future<void> registerAccount(String first, String last) =>
      _run(() => _gateway.registerAccount(first, last));

  Future<String?> profilePhotoPath() => _gateway.profilePhotoPath();

  Future<void> refreshAccount() => _gateway.refreshAccount();

  Future<void> cancelLogin() => _run(_gateway.cancelLogin);

  Future<void> logOut() => _run(() async {
    _lastLogout = await _gateway.logOut();
  });

  /// Clears the displayed error (e.g. when the user edits a field).
  void clearError() {
    if (_error == null) return;
    _error = null;
    notifyListeners();
  }

  void _onState(AuthState next) {
    if (next.runtimeType != _state.runtimeType) _error = null;
    _state = next;
    if (!_disposed) notifyListeners();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return; // duplicate submission guard
    _busy = true;
    _error = null;
    notifyListeners();
    try {
      await action();
    } on AuthFailure catch (f) {
      _error = f;
    } on Object {
      _error = const AuthFailure(AuthFailureKind.unknown);
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_stateSub?.cancel());
    unawaited(_connectionSub?.cancel());
    super.dispose();
  }
}
