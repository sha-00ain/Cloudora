// Opt-in test against the REAL Telegram network. It is skipped unless
// CLOUDORA_LIVE_TEST=true is defined, and it is never part of CI.
//
// Use a dedicated test account, never your main one. Example (PowerShell):
//
//   flutter test test/live/live_auth_test.dart `
//     --dart-define=CLOUDORA_LIVE_TEST=true `
//     --dart-define=CLOUDORA_API_ID=<your api_id> `
//     --dart-define=CLOUDORA_API_HASH=<your api_hash> `
//     --dart-define=CLOUDORA_TDJSON_PATH=C:\path\to\tdjson.dll `
//     --dart-define=CLOUDORA_TEST_PHONE=+<test number>
//
// Optionally add CLOUDORA_TEST_CODE=<code> (a login code is single-use and
// expires quickly, so this is only practical when you re-run immediately).
// The test never prints the phone number, code or any session data.
import 'dart:io';

import 'package:cloudora/app/app_config.dart';
import 'package:cloudora/domain/auth/auth_state.dart';
import 'package:cloudora/integrations/telegram/session_key_store.dart';
import 'package:cloudora/integrations/telegram/td_config.dart';
import 'package:cloudora/integrations/telegram/td_ffi_transport.dart';
import 'package:cloudora/integrations/telegram/tdlib_auth_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart' show InMemorySecretStore;

/// Like the shared `until`, but with a timeout suited to a real network.
Future<T> _waitFor<T extends AuthState>(TdlibAuthGateway g) async {
  if (g.state is T) return g.state as T;
  final s = await g.states
      .firstWhere((s) => s is T)
      .timeout(const Duration(seconds: 45));
  return s as T;
}

const _enabled = bool.fromEnvironment('CLOUDORA_LIVE_TEST');
const _libraryPath = String.fromEnvironment('CLOUDORA_TDJSON_PATH');
const _phone = String.fromEnvironment('CLOUDORA_TEST_PHONE');
const _code = String.fromEnvironment('CLOUDORA_TEST_CODE');

void main() {
  test(
    'real Telegram accepts the test number and sends a login code',
    () async {
      final dir = await Directory.systemTemp.createTemp('cloudora_live_');
      final gateway = TdlibAuthGateway(
        transportFactory: () => TdFfiTransport.start(
          libraryName: _libraryPath.isEmpty ? null : _libraryPath,
        ),
        keyStore: SessionKeyStore(InMemorySecretStore()),
        config: TdConfig(
          apiId: AppConfig.telegramApiId,
          apiHash: AppConfig.telegramApiHash,
          databaseDirectory: '${dir.path}/db',
          filesDirectory: '${dir.path}/files',
          languageCode: 'en',
          deviceModel: 'Cloudora live test',
          systemVersion: Platform.operatingSystem,
          applicationVersion: AppConfig.appVersion,
        ),
        deleteLocalData: () async {
          if (await dir.exists()) await dir.delete(recursive: true);
        },
      );
      addTearDown(() async {
        await gateway.dispose();
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      expect(_phone, isNotEmpty, reason: 'CLOUDORA_TEST_PHONE is required');
      await gateway.initialize();
      await _waitFor<AuthWaitingForPhone>(gateway);
      await gateway.submitPhoneNumber(_phone);
      final waiting = await _waitFor<AuthWaitingForCode>(gateway);
      expect(waiting.codeLength, greaterThan(0));

      if (_code.isNotEmpty) {
        await gateway.submitCode(_code);
        await gateway.states
            .firstWhere(
              (s) => s is AuthAuthorized || s is AuthWaitingForPassword,
            )
            .timeout(const Duration(seconds: 30));
      }
    },
    skip: _enabled ? false : 'opt-in: define CLOUDORA_LIVE_TEST=true',
    timeout: const Timeout(Duration(seconds: 120)),
  );
}
