import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';

import 'app/account_host.dart';
import 'app/app_edition.dart';
import 'app/bootstrap.dart';
import 'app/cloudora_app.dart';
import 'data/io/biometric_auth.dart';
import 'data/io/device_media_scanner.dart';
import 'data/io/file_account_store.dart';
import 'data/io/platform_backup.dart';
import 'domain/accounts/accounts_controller.dart';
import 'features/backup/backup_hub.dart';
import 'features/files/drive_inbox.dart';
import 'features/files/share_intake.dart';
import 'domain/security/passcode_service.dart';
import 'integrations/telegram/secret_passcode_store.dart';
import 'integrations/telegram/session_key_store.dart';
import 'integrations/telegram/tdlib_privacy_gateway.dart';
import 'integrations/telegram/tdlib_security_gateway.dart';
import 'integrations/telegram/tdlib_profile_gateway.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final settingsStore = await createSettingsStore();
  final accounts = AccountsController(
    store: FileAccountStore(await accountsFilePath()),
    wipe: wipeAccountData,
  );
  await accounts.load();
  // One app lock for the whole app, whichever account is open.
  final passcode = PasscodeService(
    SecretPasscodeStore(PlatformSecretStore()),
    biometric: defaultTargetPlatform == TargetPlatform.android
        ? SystemBiometricAuth()
        : null,
  );
  await passcode.load();

  Future<AccountSession> openAccount(AccountEntry account) async {
    final paths = await accountPaths(account.id);
    final gateway = await createTelegramGateway(paths, accountId: account.id);
    final backupStore = await createBackupStore(paths);
    final calls = createCalls(gateway);
    final app = CloudoraApp(
      // A new key per account gives every account fresh controllers.
      key: ValueKey('account-${account.id}'),
      gateway: gateway,
      disposeGateway: false,
      accounts: accounts,
      mediaScanner: IoMediaScanner(defaultMediaRoots()),
      galleryPrefs: FileGalleryPrefs(Directory(paths.indexDir)),
      settingsStore: settingsStore,
      shareIntake: Platform.isAndroid ? MethodChannelShareIntake() : null,
      calls: calls?.controller,
      chatFactory: AppEdition.current.hasChat
          ? () => createChatGateway(gateway, paths)
          : null,
      passcode: passcode,
      securityFactory: () => TdlibSecurityGateway(request: gateway.request),
      profileFactory: () => TdlibProfileGateway(request: gateway.request),
      privacyFactory: () => TdlibPrivacyGateway(request: gateway.request),
      driveInbox: AppEdition.current.hasChat ? DriveInbox() : null,
      backupHub: BackupHub(),
      backupStore: backupStore,
      backupPlatform: const PlatformBackup(),
      filesFactory: () => createFilesServices(gateway, paths),
    );
    return (
      app: app,
      close: () async {
        await calls?.close();
        await gateway.dispose();
      },
    );
  }

  runApp(AccountHost(controller: accounts, factory: openAccount));
}
