# Architecture (Phase 0 + 1)

## Layers

```
lib/
  app/            bootstrap (wiring), AppScope, theme, config, root widget
  core/logging/   AppLog: event names only, redaction
  domain/auth/    AuthState, AuthFailure, AuthGateway (interface), phone validation
  features/       auth (controller + screens), home (shell, account, files placeholder), settings
  integrations/telegram/
                  TdTransport (interface), TdFfiTransport (libtdjson via dart:ffi),
                  TdlibAuthGateway (implements AuthGateway), error mapper,
                  SessionKeyStore + SecretStore, TdConfig
  l10n/           app_en.arb, app_bn.arb (generated code is not committed)
```

Rules enforced by structure:

- Widgets depend on `AuthController` → `AuthGateway` (domain). They never see
  TDLib JSON, handles, tokens or `TdTransport`.
- Only `integrations/telegram` knows TDLib request names. Field names were
  checked against `td_api.tl` of the pinned commit.
- Later phases add `data/` (SQLite) and file repositories next to `domain/`.

## Authentication flow (state driven)

`TdlibAuthGateway` turns TDLib `updateAuthorizationState` into `AuthState`:

| TDLib state | AuthState | UI |
|---|---|---|
| (no api_id/hash) | AuthNotConfigured | explanation page |
| WaitTdlibParameters | (handled internally) | loading |
| WaitPhoneNumber | AuthWaitingForPhone | welcome → phone |
| WaitCode | AuthWaitingForCode | code screen |
| WaitPassword | AuthWaitingForPassword | password screen |
| Ready | AuthAuthorized | home shell |
| LoggingOut / Closed (unrequested) | AuthSessionEnded | "signed out" page |
| email / registration / other-device / premium | AuthUnsupportedStep | explanation |

`AuthController` adds a busy flag (duplicate-submission guard) and the
displayable error. The welcome page is a purely local step in front of
`AuthWaitingForPhone`.

## Lifecycle and concurrency

- One TDLib client per transport; `initialize()` is idempotent and a second
  call while starting returns the same future.
- The blocking `td_receive` loop runs on a background isolate; requests use
  `td_send` on the main isolate with `@extra` correlation ids and timeouts.
- Logout/cancel/dispose close TDLib (`close`/`logOut`), wait for
  `authorizationStateClosed`, then delete the key first and the files second,
  then start a fresh client. Remote messages are never deleted.

## Platform specifics

- Android: `libtdjson.so` (arm64-v8a) in `jniLibs`, loaded by name.
- Windows: `tdjson.dll` + OpenSSL/zlib DLLs + app-local VC++ runtime beside
  `cloudora.exe`; loaded by name from the executable directory.
- `android/` and `windows/` runner folders are generated in CI
  (`scripts/ci/generate_platforms.sh`) because they cannot be produced without
  a Flutter SDK, and Flutter owns that boilerplate. The overlay sets the app
  id, INTERNET permission, `allowBackup=false` and bundles the native library.
