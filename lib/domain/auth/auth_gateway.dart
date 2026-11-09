import 'auth_state.dart';

/// Provider-independent contract for Telegram account authentication.
///
/// Implementations must:
///  * never log codes, passwords, or session material;
///  * report failures as [AuthFailure];
///  * make [initialize] and [dispose] idempotent.
abstract interface class AuthGateway {
  /// Latest known state.
  AuthState get state;

  /// Emits every state change (broadcast).
  Stream<AuthState> get states;

  /// Latest known connection status.
  ConnectionStatus get connection;

  /// Emits connection-status changes (broadcast).
  Stream<ConnectionStatus> get connectionChanges;

  /// Starts the client. Restores a stored session when one exists.
  Future<void> initialize();

  /// Requests a login code for [phoneNumber] in E.164 form (e.g. +8801...).
  Future<void> submitPhoneNumber(String phoneNumber);

  /// Submits the login code received from Telegram.
  Future<void> submitCode(String code);

  /// Submits the two-step verification password (handled transiently).
  Future<void> submitPassword(String password);

  /// Starts QR-code login (no code to type): the user scans the QR code with
  /// Telegram on another device. Only from the phone-number step.
  Future<void> requestQrLogin();

  /// Submits the e-mail address Telegram asked for.
  Future<void> submitEmailAddress(String email);

  /// Submits the code Telegram sent to that e-mail address.
  Future<void> submitEmailCode(String code);

  /// Creates a new Telegram account for a number that has none.
  Future<void> registerAccount(String firstName, String lastName);

  /// Local path of the user's profile photo, or null.
  Future<String?> profilePhotoPath();

  /// Re-reads name, username, number and photo (after the profile changed).
  Future<void> refreshAccount();

  /// Asks Telegram to deliver the code another way, when permitted.
  Future<void> resendCode();

  /// Abandons an unfinished login (e.g. "use a different number"). Discards
  /// pending login state locally and returns to the phone-number step. Does
  /// nothing on Telegram's side because no session was established.
  Future<void> cancelLogin();

  /// Signs out. This asks Telegram to terminate this device's session and then
  /// deletes all local session material. If Telegram cannot be reached the
  /// local material is still deleted and the result says so.
  Future<LogoutResult> logOut();

  /// Releases native resources without logging out.
  Future<void> dispose();
}

enum LogoutResult {
  /// Session terminated on Telegram's side and local data deleted.
  sessionRevokedAndLocalDeleted,

  /// Telegram was unreachable: local data deleted, but the session may still
  /// be listed under Telegram > Settings > Devices until removed there.
  localDeletedRemoteUnconfirmed,
}
