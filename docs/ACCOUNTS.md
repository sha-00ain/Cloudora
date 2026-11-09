# Multiple accounts

Both apps can hold up to 5 Telegram accounts. Open **Profile**: the list shows every account, a tap
switches, "Add account" starts a normal Telegram sign-in for another account.

## How it works
* Only the selected account has a running Telegram client. Switching closes the current client
  completely, then starts the other one (a few seconds). Accounts that are not selected receive no
  updates, notifications or backups until you switch to them.
* The first account keeps the folders that existed before this feature (`tdlib/` and `index/` in the
  app's data folder). Further accounts live in `accounts/<id>/tdlib` and `accounts/<id>/index`.
  Nothing is moved when you update.
* The account list is a small file, `accounts.json`, next to them. It holds the display name and
  phone number shown in the list; no passwords or codes.
* The database key is the same for all accounts on the device (stored in the system key store).
* Auto backup settings, the backup ledger and Gallery favorites are per account.
* Signing out removes that account's data. If other accounts exist the app continues in the next
  one. An "Add account" that is abandoned is discarded.

## Limits
* No unread counts or messages from non-selected accounts.
* Backup runs only for the selected account, only while the app is open.
