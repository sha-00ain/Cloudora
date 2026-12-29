import 'dart:async';

import 'package:cloudora/domain/auth/auth_gateway.dart';
import 'package:cloudora/domain/auth/auth_state.dart';
import 'package:cloudora/integrations/telegram/session_key_store.dart';
import 'package:cloudora/integrations/telegram/td_transport.dart';
import 'package:flutter_test/flutter_test.dart';

/// Behaviour switches for [FakeTdTransport], standing in for Telegram.
class FakeTdServer {
  bool hasStoredSession = false;
  bool requiresPassword = false;
  String passwordHint = 'my hint';
  bool codeViaSms = false;
  bool codeCanResend = false;
  String? phoneError; // TDLib error message for setAuthenticationPhoneNumber
  int phoneErrorCode = 400;
  String? codeError;
  String? passwordError;
  bool logOutFails = false;
  bool setParametersFails = false;
  String? extraStateOnStart; // e.g. an unsupported authorization state

  String correctPassword = 'right-password';
}

/// In-memory TDLib stand-in that speaks the same JSON as the real client.
class FakeTdTransport implements TdTransport {
  FakeTdTransport(this.server);

  final FakeTdServer server;
  final _updates = StreamController<Map<String, dynamic>>.broadcast();
  final List<Map<String, dynamic>> sent = [];
  var _started = false;
  var closed = false;

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  void emit(Map<String, dynamic> update) {
    if (!_updates.isClosed) _updates.add(update);
  }

  void emitState(String type, [Map<String, dynamic> extra = const {}]) {
    emit(<String, dynamic>{
      '@type': 'updateAuthorizationState',
      'authorization_state': <String, dynamic>{'@type': type, ...extra},
    });
  }

  @override
  Future<Map<String, dynamic>> send(
    Map<String, dynamic> request, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    sent.add(request);
    if (!_started) {
      _started = true;
      scheduleMicrotask(
        () => emitState('authorizationStateWaitTdlibParameters'),
      );
    }
    const ok = <String, dynamic>{'@type': 'ok'};
    switch (request['@type']) {
      case 'setTdlibParameters':
        if (server.setParametersFails) {
          throw const TdError(401, 'Wrong database encryption key');
        }
        scheduleMicrotask(() {
          if (server.extraStateOnStart != null) {
            emitState(server.extraStateOnStart!);
          } else if (server.hasStoredSession) {
            emitState('authorizationStateReady');
          } else {
            emitState('authorizationStateWaitPhoneNumber');
          }
        });
        return ok;
      case 'setAuthenticationPhoneNumber':
        if (server.phoneError != null) {
          throw TdError(server.phoneErrorCode, server.phoneError!);
        }
        scheduleMicrotask(
          () => emitState('authorizationStateWaitCode', <String, dynamic>{
            'code_info': <String, dynamic>{
              'phone_number': (request['phone_number'] as String).substring(1),
              'type': <String, dynamic>{
                '@type': server.codeViaSms
                    ? 'authenticationCodeTypeSms'
                    : 'authenticationCodeTypeTelegramMessage',
                'length': 5,
              },
              'next_type': server.codeCanResend
                  ? <String, dynamic>{'@type': 'authenticationCodeTypeSms'}
                  : null,
              'timeout': server.codeCanResend ? 30 : 0,
            },
          }),
        );
        return ok;
      case 'resendAuthenticationCode':
        scheduleMicrotask(
          () => emitState('authorizationStateWaitCode', <String, dynamic>{
            'code_info': <String, dynamic>{
              'phone_number': '8801712345678',
              'type': <String, dynamic>{
                '@type': 'authenticationCodeTypeSms',
                'length': 5,
              },
              'timeout': 0,
            },
          }),
        );
        return ok;
      case 'checkAuthenticationCode':
        if (server.codeError != null) throw TdError(400, server.codeError!);
        scheduleMicrotask(() {
          if (server.requiresPassword) {
            emitState('authorizationStateWaitPassword', <String, dynamic>{
              'password_hint': server.passwordHint,
            });
          } else {
            emitState('authorizationStateReady');
          }
        });
        return ok;
      case 'checkAuthenticationPassword':
        if (request['password'] != server.correctPassword) {
          throw const TdError(400, 'PASSWORD_HASH_INVALID');
        }
        scheduleMicrotask(() => emitState('authorizationStateReady'));
        return ok;
      case 'getMe':
        return <String, dynamic>{
          '@type': 'user',
          'id': 1,
          'first_name': 'Test',
          'last_name': 'User',
          'usernames': <String, dynamic>{
            'active_usernames': <String>['testuser'],
          },
          'phone_number': '8801712345678',
        };
      case 'logOut':
        if (server.logOutFails) {
          throw const TdError(500, 'Network unavailable');
        }
        scheduleMicrotask(() {
          emitState('authorizationStateLoggingOut');
          emitState('authorizationStateClosed');
        });
        return ok;
      case 'close':
        scheduleMicrotask(() => emitState('authorizationStateClosed'));
        return ok;
    }
    return ok;
  }

  @override
  Future<void> close() async {
    closed = true;
    await _updates.close();
  }
}

class InMemorySecretStore implements SecretStore {
  final Map<String, String> values = {};
  var deleteAllCalls = 0;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async {
    deleteAllCalls++;
    values.remove(key);
  }

  @override
  Future<void> deleteAll() async {
    deleteAllCalls++;
    values.clear();
  }
}

/// Scripted [AuthGateway] for controller and widget tests.
class FakeAuthGateway implements AuthGateway {
  FakeAuthGateway({AuthState initial = const AuthWaitingForPhone()})
    : _state = initial;

  final _states = StreamController<AuthState>.broadcast();
  final _connections = StreamController<ConnectionStatus>.broadcast();
  AuthState _state;
  ConnectionStatus _connection = ConnectionStatus.ready;

  final List<String> calls = [];
  AuthFailure? failNext;
  Completer<void>? block;
  LogoutResult logoutResult = LogoutResult.sessionRevokedAndLocalDeleted;

  /// Called after a successful request; tests use it to advance the state.
  void Function(String call, Object? arg)? onSuccess;

  void emit(AuthState s) {
    _state = s;
    _states.add(s);
  }

  void emitConnection(ConnectionStatus c) {
    _connection = c;
    _connections.add(c);
  }

  @override
  AuthState get state => _state;
  @override
  Stream<AuthState> get states => _states.stream;
  @override
  ConnectionStatus get connection => _connection;
  @override
  Stream<ConnectionStatus> get connectionChanges => _connections.stream;

  Future<void> _record(String name, [Object? arg]) async {
    calls.add(name);
    final gate = block;
    if (gate != null) await gate.future;
    final f = failNext;
    if (f != null) {
      failNext = null;
      throw f;
    }
    onSuccess?.call(name, arg);
  }

  @override
  Future<void> initialize() async {
    // Start-up is recorded only; scripted failures/blocks target user actions.
    calls.add('initialize');
  }

  @override
  Future<void> submitPhoneNumber(String phoneNumber) =>
      _record('phone', phoneNumber);
  @override
  Future<void> submitCode(String code) => _record('code', code);
  @override
  Future<void> submitPassword(String password) => _record('password', password);
  @override
  Future<void> requestQrLogin() => _record('qr');
  @override
  Future<void> submitEmailAddress(String email) => _record('email', email);
  @override
  Future<void> submitEmailCode(String code) => _record('emailCode', code);
  @override
  Future<void> registerAccount(String firstName, String lastName) =>
      _record('register', '$firstName|$lastName');
  @override
  Future<String?> profilePhotoPath() async => null;
  @override
  Future<void> refreshAccount() => _record('refresh');
  @override
  Future<void> resendCode() => _record('resend');
  @override
  Future<void> cancelLogin() => _record('cancel');
  @override
  Future<LogoutResult> logOut() async {
    await _record('logout');
    return logoutResult;
  }

  @override
  Future<void> dispose() async {
    await _states.close();
    await _connections.close();
  }
}

/// Waits until the gateway is in a state of type [T].
Future<T> until<T extends AuthState>(AuthGateway g) async {
  if (g.state is T) return g.state as T;
  final s = await g.states
      .firstWhere((s) => s is T)
      .timeout(const Duration(seconds: 2));
  return s as T;
}

Future<void> settle() => pumpEventQueue(times: 40);
