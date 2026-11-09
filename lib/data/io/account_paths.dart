import 'package:path/path.dart' as p;

/// Where one account keeps its files. The first account (`main`) uses the
/// folders that existed before multi-account support, so updating the app
/// moves nothing; further accounts live under `accounts/<id>/`.
final class AccountPaths {
  const AccountPaths._(this.baseDir);

  factory AccountPaths.forAccount(String supportDir, String accountId) =>
      accountId == 'main'
      ? AccountPaths._(supportDir)
      : AccountPaths._(p.join(supportDir, 'accounts', accountId));

  /// Folder that holds this account's `tdlib/` and `index/`.
  final String baseDir;

  String get tdlibRoot => p.join(baseDir, 'tdlib');
  String get indexDir => p.join(baseDir, 'index');
  String get backupDir => p.join(indexDir, 'backup');
}
