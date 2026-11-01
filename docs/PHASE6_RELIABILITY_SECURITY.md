# Phase 6: reliability, security, performance

Everything below is a code or document review plus tests that CI will run for the first
time. **No measurements have been taken by the author.** Numbers appear only when a test
prints them on the machine that ran it.

## Threat model review (changes since Phase 1)
New attack surface and how it is handled:

| Area | Risk | Mitigation / status |
|---|---|---|
| File previews | Hostile image/text from a shared channel | Only the user's own private channel is indexed; images are decoded by Flutter's codecs (size cap 25 MB), text is capped at 256 KB and shown as plain selectable text, never HTML. Residual: a codec bug. |
| Delete forever | Accidental or malicious bulk deletion on Telegram | Only trashed files, confirmation dialog, chunks of 100, local row dropped only after Telegram confirms. The only caller of `deleteMessages` is `TrashService`. |
| Share sheet / drag-drop | Another app pushes files into the account | Copies go to the app cache and are uploaded into the user's own private channel; nothing is auto-shared elsewhere. The user sees them in Transfers. |
| Cache clear | Data loss | Limited to TDLib's cache of the storage chat; refused while transfers run. |
| Stale index across accounts | New account shows or acts on old account's data | `bindIndexToAccount` clears the index when the signed-in user id differs from the one recorded. First run after this update only binds (cannot know the previous owner). |
| Settings file | Tampering | Holds only theme/language; unknown values ignored. |
| Corrupt local database | App unusable | Quarantine and rebuild from Telegram (below). |

Unchanged limits: same-OS-user malware is out of scope; the Dart heap cannot be zeroed;
Telegram cloud chats are not end-to-end encrypted.

## Secure session storage review
`session_key_store.dart` generates a 32-byte `Random.secure` key stored via
`flutter_secure_storage` (Keystore on Android, DPAPI on Windows). TDLib's database is
encrypted with it; sign-out deletes the key first. Reviewed, no change needed.
Not done: hardware-key attestation, Windows Hello binding, biometric unlock.
TDLib writes its log to stderr only (no log file is configured), and app logging
(`AppLog`) is debug-only and redacts digits; nothing sensitive is passed to it.

## Dependencies
Direct dependencies and why (all imported by `lib/`): `flutter_localizations` (+`intl`
required by it), `ffi` (TDLib binding), `path`, `path_provider`, `flutter_secure_storage`,
`sqlite3` (index), `file_picker`, `desktop_drop` (Windows drop). None was found unused, so
none was removed. Licences: CI uploads `license-report` from
`scripts/ci/license_report.py`; review it before any release. `pubspec.lock` is still not
committed: download the `pubspec-lock` CI artifact and commit it to pin versions (**open gap**).
`desktop_drop` and `file_picker` are the only plugins with native code besides secure storage;
drop either if it causes build trouble.

## Database recovery
`CloudoraDatabase.openRecovering`: if the file is not a database or `PRAGMA quick_check`
fails, it is renamed `cloudora_index.db.corrupt-<ms>` (newest 3 kept), a fresh database is
created, and the user sees a one-time notice. The file list returns on the next refresh;
stars and tags (local only) are lost. A database from a newer app version is refused and
left untouched. Corruption that appears *while running* surfaces as the error screen
(Try again re-reads the same file; restart the app to trigger recovery).

## Session expiry and re-authentication
If Telegram revokes the session, TDLib reports a wait-for-phone state and the app returns to
the sign-in flow (existing Phase 1 behaviour, covered by auth tests). Signing in again with
the same account keeps the index; a different account gets a clean one.

## Network reconnection
Phase 5 connection banners plus the transfer manager's automatic retry for network and
flood-wait failures; coming back online triggers a refresh. Real-network behaviour is
unverified (see the manual checklist).

## Performance
`test/perf/large_index_test.dart` builds 20,000 files in 40 folders in memory and checks
listing, search, category counting, paging, and bulk tag lookup for correctness, printing the
elapsed time of each step (`perf:` lines in the CI log) with generous failure ceilings (5 s).
Method: Stopwatch around the repository call, single run, CI runner hardware, in-memory SQLite.
Not measured: UI frame times with large lists, memory use, cold-start time. Suggested method
on a real device: `flutter run --profile`, DevTools Performance and Memory tabs, a library of
~20k indexed files, report the device model and build mode with any figure. Lists are
`ListView` children built eagerly for the visible folder (up to 1000 rows per query); switching
to a lazy builder is the first optimisation to try if scrolling is slow, but it has not been
done without a measurement.

## Fixes in this phase
- Uploads started from a collection/tag/search view no longer land in a hidden folder.
- Stale index across accounts (above) and database recovery (above).
- Known unfixed: no automatic retry of a transfer after the app was killed beyond marking it
  interrupted; no upload size check against Telegram limits.
