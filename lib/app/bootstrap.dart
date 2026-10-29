import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../domain/auth/auth_gateway.dart';
import '../integrations/telegram/session_key_store.dart';
import '../integrations/telegram/td_config.dart';
import '../integrations/telegram/td_ffi_transport.dart';
import '../integrations/telegram/tdlib_auth_gateway.dart';
import 'app_config.dart';

/// Wires the production Telegram gateway. TDLib data lives under the
/// per-user application-support directory (never in the cache or a shared
/// folder).
Future<AuthGateway> createTelegramGateway() async {
  final support = await getApplicationSupportDirectory();
  final root = p.join(support.path, 'tdlib');

  final config = TdConfig(
    apiId: AppConfig.telegramApiId,
    apiHash: AppConfig.telegramApiHash,
    databaseDirectory: p.join(root, 'db'),
    filesDirectory: p.join(root, 'files'),
    languageCode: 'en',
    deviceModel: 'Cloudora (${Platform.operatingSystem})',
    systemVersion: Platform.operatingSystem,
    applicationVersion: AppConfig.appVersion,
  );

  return TdlibAuthGateway(
    transportFactory: () => TdFfiTransport.start(),
    keyStore: SessionKeyStore(PlatformSecretStore()),
    config: config,
    deleteLocalData: () async {
      final dir = Directory(root);
      if (await dir.exists()) await dir.delete(recursive: true);
    },
  );
}
