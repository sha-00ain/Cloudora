# Security and privacy (Phase 0 + 1)

## What is stored and how

- TDLib keeps the account session inside its local database
  (`<app support dir>/tdlib/db`), encrypted with `database_encryption_key`.
- That key is 32 random bytes (`Random.secure`), created on first run and kept
  only in `flutter_secure_storage`: Android Keystore-backed encryption;
  Windows DPAPI (tied to the Windows user account).
- Not stored: login codes, two-step password, phone number (beyond what TDLib
  itself keeps in its database).
- `use_file_database`, `use_message_database` and secret chats are off in this
  phase; `files/` stays empty.
- Android: `allowBackup=false`, so app data is excluded from cloud/device
  backups. Only the INTERNET permission is requested.
- No analytics, telemetry or crash upload. The only network peer is Telegram.

## Deletion

Sign-out and "different number" delete the key **first**, then the files, so a
file that cannot be removed (e.g. locked on Windows) is undecryptable. A
database whose key is missing is discarded on the next start. This is
crypto-erasure, not forensic wiping: file-system remnants and the decrypted
copies that existed in memory are out of scope.

## Logging

`AppLog` accepts event names and category fields only; values pass through
number redaction. Codes, passwords, keys, phone numbers and request payloads
are never passed to it. TDLib's own log verbosity is left at its default for
this phase (revisit in Phase 6).

## Threat model

| Threat | Status |
|---|---|
| Stolen, locked device | Android: Keystore + device lock. Windows: DPAPI protects only against *other* Windows accounts, not a logged-in thief. |
| Compromised local user / malware as the same user | **Not protected.** Same-user code can call DPAPI/Keystore-backed APIs or read process memory. |
| Session theft by copying files | Mitigated: database is encrypted; the key lives in OS secure storage, not beside the data. |
| Password in memory | Held as a Dart `String` until garbage-collected; Dart cannot zero it. Accepted limitation. |
| Malicious server content | Phase 1 shows only the user's own profile fields as plain text. Re-assess with file previews. |
| Dependency compromise | Actions pinned to SHAs; TDLib/OpenSSL pinned to commits/tags; licence report in CI. `pubspec.lock` not yet committed (**gap**). |
| API credential extraction from the binary | Possible by design; keep builds with credentials private. |
| Remote deletion / destructive actions | No destructive remote operation exists yet; sign-out never deletes messages. |
| Network loss | Handled as a status, not an error; logout reports unconfirmed remote revocation. |
| End-to-end encryption | Not claimed. Ordinary Telegram cloud chats are not end-to-end encrypted. |

## App passcode lock (Phase 17)

* 4-8 digits; stored only as a salted HMAC-SHA256 (20,000 rounds) in the platform secure storage
  (`cloudora.passcode.v1`). The digits themselves are never stored or logged.
* Lock-out: after every 5 wrong tries the app waits 30 s x n.
* It hides the app screen on this device. It does **not** protect the Telegram account, the files
  Telegram stores on the device, or app-switcher snapshots, and there is no biometric unlock.
* If secure storage cannot be read the lock fails open (the app opens) instead of locking the user
  out of their own data; a forgotten passcode is removed by signing out / clearing app data.

## Per-account keys (Phase 17 fix)

Each account has its own database key (`cloudora.tdlib.db_key.v1[.<account id>]`). Signing out of an
account deletes only that key. An earlier draft of the multi-account code (never released) used one shared entry, which would have made a sign-out remove
the key of every account.

## Secrets handling for contributors

`.gitignore` blocks `.env*`, keystores, `*.session`, `td.binlog`, DLL/SO files.
`scripts/ci/check_no_secrets.sh` runs in CI and before packaging. Never paste a
real session, password or api_hash into issues, chats or commits.

## Android release signing (before any public release)

The CI APK is debug-signed (Flutter default) for testing only. For a release:
create an upload keystore locally, store it and its passwords as GitHub
Secrets, and add a signing step; never commit `key.properties` or keystores.
Not done in this phase.
