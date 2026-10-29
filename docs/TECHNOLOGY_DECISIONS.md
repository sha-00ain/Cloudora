# Technology decisions

Evidence was gathered from official pages and package listings during
Phase 0. Items marked *unverified* could not be confirmed.

## ADR-1: Telegram client = TDLib via our own thin FFI layer

| Option | Android | Windows | Maintenance | Licence | Notes |
|---|---|---|---|---|---|
| **TDLib (tdlib/td) JSON interface** | official build scripts (JSON target) | official recipe (vcpkg + CMake) | very active; 1.8.69 pinned (`0e88653`) | Boost-1.0 | Official; handles auth, 2FA, sessions, flood waits, reconnects, file transfer. Exports `td_create_client_id/td_send/td_receive/td_execute` (checked in the pinned header). |
| `tdlib_ex` 0.45.0 (Dart wrapper) | no bundled binaries | no bundled binaries | active (published days before research) | MIT | Generated classes for `td_api.tl`; binaries must be supplied. |
| `tdlib` (i-Naji) 1.6.0 | bundled | not bundled | ~2 years old; depends on a discontinued package | – | Rejected. |
| `handy_tdlib_next` 2.3.14 | bundled, TDLib 1.8.36 (old) | **not supported** | active | – | Android only. Rejected. |
| `libtdjson` 0.2.2 | yes | **not supported** | – | – | Rejected. |
| `tdlib2` 1.8.64 | claims prebuilt android-arm64 | claims prebuilt windows-x64 | new | *unverified* | Could not verify licence, SDK constraints or binary provenance. Not adopted. |
| Pure Dart MTProto (`t`/`tg`) | – | – | small community project (15 stars) | MIT | `t` only serializes objects (no auth/key exchange); `tg` login/2FA/files/flood-wait not documented. Rejected for Phase 1. |
| Bot API | – | – | – | – | Cannot do user-account login. Not an option (requirement). |

**Decision.** Use TDLib built from a pinned commit and call only four C
functions through `dart:ffi` (`td_create_client_id`, `td_send`, `td_receive`,
`td_execute` is reserved). Reasons: only the official client covers every
required behaviour; avoids a 10k-line generated Dart API tied to a binary
version; we control the exact binary; the CI proves it builds and loads.
**Trade-off:** requests/responses are JSON maps, so field names are our
responsibility; mitigated by tests against a fake TDLib and by checking names
against the pinned `td_api.tl`.

## ADR-2: Secure storage = flutter_secure_storage ^9.2.4

Stores one value: the random key for TDLib's encrypted database. Android uses
Keystore-backed encryption; Windows uses DPAPI-protected storage. The plugin's
Windows build needs ATL headers (CI checks this). Alternatives (raw Credential
Manager via FFI) can be revisited in Phase 6.

## ADR-3: State management = ChangeNotifier + InheritedWidget

Two controllers; no third-party state library keeps the app small. Revisit
when Phase 2 adds list-heavy screens.

## ADR-4: Platform folders generated in CI

`flutter create` output (Gradle, CMake, runner) is not committed. The overlay
script is idempotent and verified inside the workflows. Cost: the Android
application id `com.cloudora.app` is applied by script; it is **provisional**
and must be finalized before the first public release.

## ADR-5: Pinned, reproducible native builds

`native/pins.env` pins Flutter 3.41.9, TDLib 1.8.69 + commit, OpenSSL 3.5.9
(LTS). GitHub Actions are pinned to commit SHAs. Runner images (NDK, Visual
Studio, vcpkg) still float; build info is printed on every run.

## Reference project

`caamer20/Telegram-Drive` (Tauri + Rust + React, `grammers` client, MIT)
treats Saved Messages and private channels as folders. Used only as research.
No code, branding or screens were copied. Cloudora differs: Flutter + TDLib,
and (Phase 2) folders are virtual metadata independent of Telegram channels.

## Open decisions

- Limits of Telegram file sizes/storage: to be verified from official sources
  in Phase 3; nothing is promised until then.
- Remote metadata backup for folder recovery: Phase 2 investigation.
- 32-bit Android and x86 ABIs are not built.
