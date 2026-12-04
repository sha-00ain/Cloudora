# Security and privacy (Phase 0 + 1)

## What is stored and how

- TDLib keeps the account session inside its local database
  (`<app support dir>/tdlib/db`), encrypted with `database_encryption_key`.
- That key is 32 random bytes (`Random.secure`), created on first run and kept
  only in `flutter_secure_storage`: Android Keystore-backed encryption;
  Windows DPAPI (tied to the Windows user account).
- Not stored: login codes, two-step password, phone number (beyond what TDLib
  itself keeps in its database).
- `use_file_database` and `use_message_database` are off in this
  phase (secret chats are on in the full edition only: TDLib then keeps their keys in its encrypted database); `files/` stays empty.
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
  Telegram stores on the device, or app-switcher snapshots, and there is no fingerprint / face unlock is now available on Android (second round): the phone checks, Cloudora stores only an on/off flag, it
opens the real mode (never the decoy) and is refused during a wrong-passcode lock-out.
* If secure storage cannot be read the lock fails open (the app opens) instead of locking the user
  out of their own data; a forgotten passcode is removed by signing out / clearing app data.

## Encrypted vault, decoy passcode and hidden chats (Phase 22)

**Vault.** Files are encrypted on this device before upload (AES-256-GCM, a key from the password
with PBKDF2-HMAC-SHA256 and a random salt per file, 1 MiB chunks with the header authenticated, so
changed, reordered or cut-off files are rejected). Limits, stated plainly:
* File names, sizes and upload times stay visible to Telegram. Only the content is protected.
* A forgotten password cannot be recovered by anyone, including this app.
* The password is asked each time and never stored. Anyone who guesses it can open the file, so use a long one.
* Encryption runs in Dart and is slower than native code on very large files.
* While encrypting, a temporary encrypted copy exists in the app's temp folder; it is removed at the
  next start. The original file is never changed. A decrypted copy is a normal file in the download folder.

**Decoy passcode, hidden chats, Lock now.** These keep casual onlookers out. They do not protect against
someone who can read the device storage or Telegram itself. Hidden chats are removed from the chat
list and the unread badge only; the chat search, forwarding lists and system notifications are not
filtered, and the chat still exists in the official app. The passcode, decoy hash and the hidden chat
ids are kept in the platform's secure storage. In decoy mode the decoy and hidden-chat settings are not
shown. A decoy passcode must differ from the real passcode.

Phase 27: Android **screenshot block** (`FLAG_SECURE`, setting under Privacy and security) hides Cloudora from screenshots,
screen recording and the recent-apps preview; it affects only Cloudora's window. Not done yet (native plugins, no device to test):
biometric unlock.

## Secret chats (Phase 31)
Started from a contact. They are end-to-end encrypted by Telegram, exist only on this device and cannot be forwarded,
reacted to or scheduled; Cloudora hides those actions there. They are not included in Drive or exports beyond what you open.

## Link warnings, proxy, ZIP (Phases 24 and 25)

* **Link and file warnings** are simple local rules (shortened links, IP addresses, look-alike `xn--` names,
  `user@host` tricks, program files, double extensions). They can miss dangerous links and can flag harmless ones.
* **Proxy**: the proxy owner can see connection metadata (that you connect to Telegram, when and how much). Telegram's own encryption still protects message content from it. Cloudora provides and recommends none. Proxy passwords and MTProto secrets are handed to TDLib and never read back or logged by the app.
* **ZIP extraction** refuses names that could write outside the target folder (absolute paths, `..`, drive letters)
  before writing anything, and limits archive size, unpacked size and entry count.

## Import and delete safety (Phase 21)

Imported files come from chats you do not own. "Delete forever" only deletes Telegram messages that
are in the Cloudora storage chat; for any other chat it forgets the local row and leaves Telegram
untouched.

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

- Location is read only when you choose "Here" or "Live location"; live updates run only while the app is open. Nothing is sent otherwise.

- Voice calls (when the engine is built in): the microphone is used only during a call; the call key stays in memory; audio goes through Telegram's servers or peer-to-peer as chosen by Telegram (the "Allow P2P" setting of the call). An ongoing-call notification is shown while a call is active.
