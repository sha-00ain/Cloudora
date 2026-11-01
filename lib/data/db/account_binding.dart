import '../../integrations/telegram/td_transport.dart';
import 'cloudora_database.dart';

const String accountKey = 'account_user_id';

/// Makes sure the local index belongs to the signed-in Telegram account.
///
/// Sign-out wipes the index, but a session that Telegram revoked (or TDLib data
/// removed by hand) does not. If a *different* account then signs in, the old
/// index and its storage-channel id would be wrong, so it is cleared. Stars,
/// tags and the file list are then rebuilt from the new account's channel.
///
/// Returns true when data was cleared. If the account cannot be determined
/// (offline), nothing is changed and nothing is bound.
Future<bool> bindIndexToAccount(CloudoraDatabase db, TdRequest request) async {
  final int id;
  try {
    final me = await request(<String, dynamic>{'@type': 'getMe'});
    final raw = me['id'];
    if (raw is! int) return false;
    id = raw;
  } on Object {
    return false;
  }
  final bound = await db.read(accountKey);
  if (bound == '$id') return false;
  var cleared = false;
  if (bound != null) {
    db.clearAll();
    cleared = true;
  }
  await db.write(accountKey, '$id');
  return cleared;
}
