# Testing

## Layout

| Path | What it covers |
|---|---|
| `test/domain/phone_validation_test.dart` | E.164 building, trunk zero, bad inputs, length limits, code format |
| `test/integrations/td_error_mapper_test.dart` | Telegram error → `AuthFailure` (phone, code, password, flood wait, session, credentials, timeout) |
| `test/integrations/session_key_store_test.dart` | key creation, reuse, deletion, empty value |
| `test/integrations/tdlib_auth_gateway_test.dart` | full gateway against a **fake TDLib server**: start-up, restore, login, resend, 2FA, errors, unsupported steps, cancel, logout (online/offline), revoked session, connection states |
| `test/features/auth_controller_test.dart` | busy guard, error lifecycle, forwarding |
| `test/features/auth_resend_test.dart` | resend button: visible-but-disabled during cooldown (and a tap cannot reach the gateway), live countdown, enabled after cooldown and sends exactly once, enabled at once when no wait, absent when Telegram offers no other method |
| `test/features/auth_flow_test.dart` | widget flows: welcome → phone → code → password → home → sign out, error and loading states, wide/narrow layout, Bangla |
| `test/domain/entry_names_test.dart` | name validation, unique names, folder paths, caption codec |
| `test/data/database_test.dart` | schema creation/versioning, newer-DB refusal, rollback, reopen |
| `test/data/folder_repository_test.dart`, `file_repository_test.dart` | folder tree ops, cycles, conflicts, removal modes, trash/restore |
| `test/domain/index_reconciler_test.dart` | new/updated/missing/restored files, incomplete listings, other chats |
| `test/domain/index_snapshot_test.dart` | export/import, recovery, conflict-safe placement, bad input |
| `test/integrations/tdlib_remote_index_source_test.dart` | paging, parsing, failures, channel create/adopt, read-only requests |
| `test/domain/transfer_manager_test.dart` | upload/download state machine with a fake backend: success, folders, clashes, concurrency limit, cancel, failures, auto-retry, restart recovery, disk full |
| `test/integrations/tdlib_transfer_backend_test.dart` | TDLib requests and update handling: progress, early/other updates, errors, cancel, cache release, error mapping |
| `test/data/transfer_repository_test.dart` | transfer persistence, duplicate index, requeue, interrupt |
| `test/features/files_controller_test.dart` | Files screen logic: setup, refresh, folders, uploads, downloads, retry |
| `test/features/files_page_test.dart` | Files widgets: setup card, browsing, new folder, duplicate message, missing badge, transfers sheet |
| `test/domain/format_bytes_test.dart` | size formatting, safe disk file names |
| `test/app/version_test.dart` | app version equals pubspec; no credentials in default build |
| `scripts/native/Test-WindowsDependencies.ps1` | PowerShell (no Pester), run in CI *workflow-lint*: API-set / UCRT / VC++ runtime / System32 / genuinely-missing DLL classification and dumpbin output parsing |
| `test/live/live_auth_test.dart` | **opt-in**, real Telegram, skipped by default |

Shared fakes: `test/support/fakes.dart`. No ordinary test needs a Telegram
account, credentials, the network or the native library.

## Running

CI runs `flutter test` (workflow **CI**). Locally (if you ever have Flutter):
`flutter pub get && flutter gen-l10n && flutter test`.
Live test: see the header of `test/live/live_auth_test.dart`.

## Honest status

- All tests above are **written but have not been executed** by the author:
  the authoring environment had no Flutter SDK. Do not read this repo's
  history as "tests passed" until the CI run is green.
- Static checks that *were* run: bracket/string balance and import resolution
  for all Dart files, ARB key and placeholder parity (en/bn), shell/Python
  syntax, secret scan.
- The live test has never run. Real TDLib behaviour (exact error strings,
  state ordering) is therefore **unverified**; the error mapper matches on
  documented Telegram error names and on the HTTP-like codes.

## Phase 4 tests

`test/data/file_query_test.dart` (filters, categories vs `categoryOf`, sorting,
paging), `tag_repository_test.dart`, `test/domain/trash_service_test.dart`
(purge safety, chunking, failure keeps rows), `file_preview_service_test.dart`,
the Phase 4 group in `files_controller_test.dart`, and widget tests in
`files_page_test.dart` (wide/narrow layout, star, selection, delete-forever
confirmation). None of these have been executed by the author; CI is the first run.

## Known gaps

No golden/screenshot tests, no Windows UI automation, no Android instrumentation,
no coverage threshold, no performance/memory measurement (Phase 6).
Windows start-up smoke test is not run in CI (needs a desktop session); CI only
verifies the bundle layout and that `tdjson.dll` loads and exports the API.

## Lessons

Do not call `pumpWidget(CloudoraApp(...))` twice in one test to switch scenarios:
Flutter reuses the mounted app's State, which keeps the **first** gateway.
Use one pumped app per scenario (see `test/features/auth_resend_test.dart`).
