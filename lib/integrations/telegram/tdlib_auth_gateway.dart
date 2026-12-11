import 'dart:async';

import '../../core/logging/redacted_logger.dart';
import '../../domain/auth/auth_gateway.dart';
import '../../domain/auth/auth_state.dart';
import 'session_key_store.dart';
import 'td_config.dart';
import 'td_error_mapper.dart';
import 'td_transport.dart';

enum _CloseReason { none, logout, dispose }

/// [AuthGateway] backed by TDLib's JSON interface.
///
/// All request/field names below were checked against td_api.tl of the pinned
/// TDLib commit (see docs/TELEGRAM_INTEGRATION.md).
final class TdlibAuthGateway implements AuthGateway {
  TdlibAuthGateway({
    required TdTransportFactory transportFactory,
    required SessionKeyStore keyStore,
    required TdConfig config,
    required Future<void> Function() deleteLocalData,
    Duration logoutTimeout = const Duration(seconds: 30),
  }) : _factory = transportFactory,
       _keyStore = keyStore,
       _config = config,
       _deleteLocalData = deleteLocalData,
       _logoutTimeout = logoutTimeout;

  final TdTransportFactory _factory;
  final SessionKeyStore _keyStore;
  final TdConfig _config;
  final Future<void> Function() _deleteLocalData;
  final Duration _logoutTimeout;

  final _stateController = StreamController<AuthState>.broadcast();
  final _connectionController = StreamController<ConnectionStatus>.broadcast();
  final _rawUpdates = StreamController<Map<String, dynamic>>.broadcast();

  AuthState _state = const AuthInitializing();
  ConnectionStatus _connection = ConnectionStatus.connecting;

  TdTransport? _transport;
  StreamSubscription<Map<String, dynamic>>? _subscription;
  Future<void>? _starting;
  _CloseReason _closeReason = _CloseReason.none;
  Completer<void>? _closed;
  var _disposed = false;

  @override
  AuthState get state => _state;

  @override
  Stream<AuthState> get states => _stateController.stream;

  @override
  ConnectionStatus get connection => _connection;

  @override
  Stream<ConnectionStatus> get connectionChanges =>
      _connectionController.stream;

  // ---------------------------------------------------------------- start

  @override
  Future<void> initialize() {
    if (_disposed || _transport != null) return Future<void>.value();
    return _starting ??= _start().whenComplete(() => _starting = null);
  }

  Future<void> _start() async {
    if (!_config.hasCredentials) {
      _emit(const AuthNotConfigured());
      return;
    }
    _emit(const AuthInitializing());
    try {
      final transport = await _factory();
      _transport = transport;
      // ignore: cancel_subscriptions
      _subscription = transport.updates.listen(
        (u) => unawaited(_onUpdate(u)),
        onError: (Object _) {},
      );
      // The first request starts TDLib's client, which then reports its
      // authorization state through updates.
      unawaited(
        transport
            .send(<String, dynamic>{'@type': 'getOption', 'name': 'version'})
            .then<void>((_) {})
            .catchError((Object _) {}),
      );
    } on Object catch (e) {
      AppLog.event('start_failed', {'type': e.runtimeType.toString()});
      final nativeProblem = e is ArgumentError || e is UnsupportedError;
      _emit(
        AuthStartupFailed(
          nativeProblem
              ? const AuthFailure(AuthFailureKind.nativeUnavailable)
              : mapTdError(e),
        ),
      );
    }
  }

  // -------------------------------------------------------------- updates

  Future<void> _onUpdate(Map<String, dynamic> update) async {
    if (!_rawUpdates.isClosed) _rawUpdates.add(update);
    // Telegram sends the folder list once, right after sign-in, long before
    // the chat screens exist; keep it for them.
    if (update['@type'] == 'updateChatFolders') _chatFolders = update;
    try {
      switch (update['@type']) {
        case 'updateAuthorizationState':
          final s = update['authorization_state'];
          if (s is Map<String, dynamic>) await _onAuthorizationState(s);
        case 'updateConnectionState':
          final s = update['state'];
          if (s is Map<String, dynamic>) _onConnectionState(s);
      }
    } on Object catch (e) {
      AppLog.event('update_failed', {'type': e.runtimeType.toString()});
    }
  }

  void _onConnectionState(Map<String, dynamic> s) {
    final next = switch (s['@type']) {
      'connectionStateReady' => ConnectionStatus.ready,
      'connectionStateUpdating' => ConnectionStatus.updating,
      'connectionStateWaitingForNetwork' => ConnectionStatus.waitingForNetwork,
      _ => ConnectionStatus.connecting,
    };
    if (next == _connection) return;
    _connection = next;
    if (!_connectionController.isClosed) _connectionController.add(next);
  }

  Future<void> _onAuthorizationState(Map<String, dynamic> s) async {
    final type = s['@type'] as String? ?? '';
    switch (type) {
      case 'authorizationStateWaitTdlibParameters':
        await _sendParameters();
      case 'authorizationStateWaitPhoneNumber':
        _emit(const AuthWaitingForPhone());
      case 'authorizationStateWaitCode':
        _emit(_codeState(s));
      case 'authorizationStateWaitPassword':
        _emit(
          AuthWaitingForPassword(hint: (s['password_hint'] as String?) ?? ''),
        );
      case 'authorizationStateWaitEmailAddress':
        _emit(const AuthWaitingForEmail());
      case 'authorizationStateWaitEmailCode':
        final info = (s['code_info'] as Map<String, dynamic>?) ?? const {};
        _emit(
          AuthWaitingForEmailCode(
            emailPattern: (info['email_address_pattern'] as String?) ?? '',
            codeLength: (info['length'] as num?)?.toInt() ?? 6,
          ),
        );
      case 'authorizationStateWaitOtherDeviceConfirmation':
        _emit(AuthWaitingForQr((s['link'] as String?) ?? ''));
      case 'authorizationStateWaitRegistration':
        _emit(const AuthWaitingForRegistration());
      case 'authorizationStateWaitPremiumPurchase':
        _emit(AuthUnsupportedStep(type));
      case 'authorizationStateReady':
        _emit(const AuthAuthorized(null));
        unawaited(_loadAccount());
      case 'authorizationStateLoggingOut':
        if (_closeReason == _CloseReason.logout) {
          _emit(const AuthLoggingOut());
        }
      case 'authorizationStateClosing':
        break;
      case 'authorizationStateClosed':
        await _onClosed();
      default:
        _emit(AuthUnsupportedStep(type));
    }
  }

  AuthWaitingForCode _codeState(Map<String, dynamic> s) {
    final info = (s['code_info'] as Map<String, dynamic>?) ?? const {};
    final type = (info['type'] as Map<String, dynamic>?) ?? const {};
    final delivery = switch (type['@type']) {
      'authenticationCodeTypeTelegramMessage' => CodeDelivery.telegramApp,
      'authenticationCodeTypeSms' ||
      'authenticationCodeTypeSmsWord' ||
      'authenticationCodeTypeSmsPhrase' => CodeDelivery.sms,
      'authenticationCodeTypeCall' ||
      'authenticationCodeTypeFlashCall' ||
      'authenticationCodeTypeMissedCall' => CodeDelivery.call,
      _ => CodeDelivery.other,
    };
    return AuthWaitingForCode(
      phoneNumber: (info['phone_number'] as String?) ?? '',
      delivery: delivery,
      codeLength: (type['length'] as num?)?.toInt() ?? 5,
      canResend: info['next_type'] != null,
      resendTimeoutSeconds: (info['timeout'] as num?)?.toInt() ?? 0,
    );
  }

  Future<void> _sendParameters() async {
    final transport = _transport;
    if (transport == null) return;
    try {
      final key = await _keyStore.getOrCreateDatabaseKey();
      // A brand-new key cannot open an older database: discard it.
      if (key.freshlyCreated) await _deleteLocalData();
      await transport.send(<String, dynamic>{
        '@type': 'setTdlibParameters',
        'use_test_dc': false,
        'database_directory': _config.databaseDirectory,
        'files_directory': _config.filesDirectory,
        'database_encryption_key': key.base64Value,
        'use_file_database': false,
        'use_chat_info_database': true,
        'use_message_database': false,
        'use_secret_chats': _config.useSecretChats,
        'api_id': _config.apiId,
        'api_hash': _config.apiHash,
        'system_language_code': _config.languageCode,
        'device_model': _config.deviceModel,
        'system_version': _config.systemVersion,
        'application_version': _config.applicationVersion,
      });
    } on Object catch (e) {
      final failure = mapTdError(e);
      AppLog.event('parameters_failed', {'kind': failure.kind.name});
      // Release the client so "try again" starts a clean one.
      await _teardownTransport();
      if (failure.kind == AuthFailureKind.sessionRevoked) {
        // Existing database cannot be opened (e.g. key lost). Discard it.
        await _wipeLocal();
        _emit(const AuthSessionEnded());
      } else {
        _emit(AuthStartupFailed(failure));
      }
    }
  }

  static int? _smallPhotoId(Map<String, dynamic> me) {
    final photo = me['profile_photo'];
    if (photo is! Map) return null;
    final small = photo['small'];
    if (small is! Map) return null;
    return (small['id'] as num?)?.toInt();
  }

  @override
  Future<String?> profilePhotoPath() async {
    final transport = _transport;
    final s = _state;
    final id = s is AuthAuthorized ? s.account?.photoFileId : null;
    if (transport == null || id == null) return null;
    try {
      final r = await transport.send(<String, dynamic>{
        '@type': 'downloadFile',
        'file_id': id,
        'priority': 8,
        'offset': 0,
        'limit': 0,
        'synchronous': true,
      }, timeout: const Duration(seconds: 30));
      final local = r['local'];
      final path = local is Map ? local['path'] : null;
      final done = local is Map && local['is_downloading_completed'] == true;
      return done && path is String && path.isNotEmpty ? path : null;
    } on Object {
      return null;
    }
  }

  @override
  Future<void> refreshAccount() => _loadAccount();

  Future<void> _loadAccount() async {
    final transport = _transport;
    if (transport == null) return;
    try {
      final me = await transport.send(<String, dynamic>{'@type': 'getMe'});
      final first = (me['first_name'] as String?) ?? '';
      final last = (me['last_name'] as String?) ?? '';
      final usernames = (me['usernames'] as Map<String, dynamic>?) ?? const {};
      final active = (usernames['active_usernames'] as List<dynamic>?) ?? [];
      final username = active.isEmpty ? null : active.first as String;
      final phone = me['phone_number'] as String?;
      var name = '$first $last'.trim();
      if (name.isEmpty) name = username ?? (phone == null ? '' : '+$phone');
      if (_state is AuthAuthorized) {
        _emit(
          AuthAuthorized(
            AccountInfo(
              displayName: name,
              username: username,
              phoneNumber: (phone == null || phone.isEmpty) ? null : '+$phone',
              photoFileId: _smallPhotoId(me),
            ),
          ),
        );
      }
    } on Object catch (e) {
      AppLog.event('get_me_failed', {'type': e.runtimeType.toString()});
    }
  }

  Future<void> _onClosed() async {
    final reason = _closeReason;
    await _teardownTransport();
    final closed = _closed;
    if (closed != null && !closed.isCompleted) closed.complete();
    if (_disposed || reason != _CloseReason.none) return;
    // Closed without being asked: Telegram ended the session (revoked/expired).
    await _wipeLocal();
    _emit(const AuthSessionEnded());
  }

  // ------------------------------------------------------------- requests

  Future<void> _call(Map<String, dynamic> request) async {
    final transport = _transport;
    if (transport == null) throw const AuthFailure(AuthFailureKind.unknown);
    try {
      await transport.send(request);
    } on Object catch (e) {
      throw mapTdError(e);
    }
  }

  /// Generic request for other integration classes (for example the file
  /// index). Only allowed while signed in. [TdError] is passed through
  /// unchanged so callers can react to specific Telegram errors.
  Future<Map<String, dynamic>> request(
    Map<String, dynamic> request, {
    Duration timeout = const Duration(seconds: 30),
  }) {
    final transport = _transport;
    if (transport == null || _state is! AuthAuthorized) {
      throw const AuthFailure(AuthFailureKind.unknown);
    }
    return transport.send(request, timeout: timeout);
  }

  /// Every TDLib update (file progress, message send results, ...), for
  /// integration classes such as the transfer backend. Contains no secrets
  /// by itself but is never logged.
  Stream<Map<String, dynamic>> get tdUpdates => _rawUpdates.stream;

  Map<String, dynamic>? _chatFolders;

  /// The latest `updateChatFolders`, or null if none arrived yet.
  Map<String, dynamic>? get chatFoldersSnapshot => _chatFolders;

  @override
  Future<void> submitPhoneNumber(String phoneNumber) {
    if (_state is! AuthWaitingForPhone) {
      throw const AuthFailure(AuthFailureKind.unknown);
    }
    return _call(<String, dynamic>{
      '@type': 'setAuthenticationPhoneNumber',
      'phone_number': phoneNumber,
      'settings': <String, dynamic>{
        '@type': 'phoneNumberAuthenticationSettings',
        'allow_flash_call': false,
        'allow_missed_call': false,
        'is_current_phone_number': false,
        'has_unknown_phone_number': false,
        'allow_sms_retriever_api': false,
        'authentication_tokens': <String>[],
      },
    });
  }

  @override
  Future<void> submitCode(String code) {
    if (_state is! AuthWaitingForCode) {
      throw const AuthFailure(AuthFailureKind.unknown);
    }
    return _call(<String, dynamic>{
      '@type': 'checkAuthenticationCode',
      'code': code.trim(),
    });
  }

  @override
  Future<void> submitPassword(String password) {
    if (_state is! AuthWaitingForPassword) {
      throw const AuthFailure(AuthFailureKind.unknown);
    }
    return _call(<String, dynamic>{
      '@type': 'checkAuthenticationPassword',
      'password': password,
    });
  }

  @override
  Future<void> requestQrLogin() {
    // Telegram also allows it while a code is pending: "no code? use QR".
    if (_state is! AuthWaitingForPhone && _state is! AuthWaitingForCode) {
      throw const AuthFailure(AuthFailureKind.unknown);
    }
    return _call(<String, dynamic>{
      '@type': 'requestQrCodeAuthentication',
      'other_user_ids': <int>[],
    });
  }

  @override
  Future<void> submitEmailAddress(String email) {
    if (_state is! AuthWaitingForEmail) {
      throw const AuthFailure(AuthFailureKind.unknown);
    }
    return _call(<String, dynamic>{
      '@type': 'setAuthenticationEmailAddress',
      'email_address': email.trim(),
    });
  }

  @override
  Future<void> submitEmailCode(String code) {
    if (_state is! AuthWaitingForEmailCode) {
      throw const AuthFailure(AuthFailureKind.unknown);
    }
    return _call(<String, dynamic>{
      '@type': 'checkAuthenticationEmailCode',
      'code': <String, dynamic>{
        '@type': 'emailAddressAuthenticationCode',
        'code': code.trim(),
      },
    });
  }

  @override
  Future<void> registerAccount(String firstName, String lastName) {
    if (_state is! AuthWaitingForRegistration) {
      throw const AuthFailure(AuthFailureKind.unknown);
    }
    return _call(<String, dynamic>{
      '@type': 'registerUser',
      'first_name': firstName.trim(),
      'last_name': lastName.trim(),
    });
  }

  @override
  Future<void> resendCode() {
    final s = _state;
    if (s is! AuthWaitingForCode || !s.canResend) {
      throw const AuthFailure(AuthFailureKind.unknown);
    }
    return _call(<String, dynamic>{
      '@type': 'resendAuthenticationCode',
      'reason': <String, dynamic>{'@type': 'resendCodeReasonUserRequest'},
    });
  }

  // --------------------------------------------------------------- logout

  @override
  Future<void> cancelLogin() async {
    final transport = _transport;
    _closeReason = _CloseReason.logout;
    _emit(const AuthInitializing());
    if (transport != null) {
      final closed = _closed = Completer<void>();
      try {
        await transport.send(<String, dynamic>{
          '@type': 'close',
        }, timeout: const Duration(seconds: 10));
      } on Object {
        // Torn down below regardless.
      }
      await closed.future.timeout(
        const Duration(seconds: 10),
        onTimeout: () {},
      );
      await _teardownTransport();
    }
    await _wipeLocal();
    _closeReason = _CloseReason.none;
    _closed = null;
    await _start();
  }

  @override
  Future<LogoutResult> logOut() async {
    final transport = _transport;
    _closeReason = _CloseReason.logout;
    _emit(const AuthLoggingOut());

    var confirmed = false;
    if (transport != null) {
      final closed = _closed = Completer<void>();
      try {
        // Terminates this session on Telegram, then TDLib closes itself.
        await transport.send(<String, dynamic>{
          '@type': 'logOut',
        }, timeout: _logoutTimeout);
        confirmed = true;
      } on Object {
        if (closed.isCompleted) {
          // TDLib already closed after logging out.
          confirmed = true;
        } else {
          // Telegram unreachable: close the client without remote revocation.
          try {
            await transport.send(<String, dynamic>{
              '@type': 'close',
            }, timeout: const Duration(seconds: 10));
          } on Object {
            // Handled by the teardown below.
          }
        }
      }
      await closed.future.timeout(_logoutTimeout, onTimeout: () {});
      await _teardownTransport();
    }

    await _wipeLocal();
    _closeReason = _CloseReason.none;
    _closed = null;
    await _start();
    return confirmed
        ? LogoutResult.sessionRevokedAndLocalDeleted
        : LogoutResult.localDeletedRemoteUnconfirmed;
  }

  /// Deletes the encryption key first (so any leftover database is
  /// unreadable), then the files.
  Future<void> _wipeLocal() async {
    await _keyStore.deleteAll();
    try {
      await _deleteLocalData();
    } on Object catch (e) {
      // Files may be locked briefly (Windows). Without the key they are
      // undecryptable and are replaced on the next start.
      AppLog.event('wipe_files_failed', {'type': e.runtimeType.toString()});
    }
  }

  Future<void> _teardownTransport() async {
    final sub = _subscription;
    final transport = _transport;
    _subscription = null;
    _transport = null;
    await sub?.cancel();
    await transport?.close();
  }

  // -------------------------------------------------------------- dispose

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _closeReason = _CloseReason.dispose;
    final transport = _transport;
    if (transport != null) {
      final closed = _closed = Completer<void>();
      try {
        await transport.send(<String, dynamic>{
          '@type': 'close',
        }, timeout: const Duration(seconds: 5));
        await closed.future.timeout(
          const Duration(seconds: 5),
          onTimeout: () {},
        );
      } on Object {
        // Best effort: the transport is torn down regardless.
      }
    }
    await _teardownTransport();
    await _stateController.close();
    await _connectionController.close();
    await _rawUpdates.close();
  }

  void _emit(AuthState next) {
    _state = next;
    if (!_stateController.isClosed) _stateController.add(next);
  }
}
