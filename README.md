> **Status:** the Flutter app has been removed. Cloudora is now two small native clients: the Windows client in `rust/` and the Android client in `kotlin-android/`. Builds start automatically on every push (Actions: *Rust client*, *Android (Kotlin)*). Sections below that mention Flutter are historical.

# Cloudora

**Your files. Your space.**

Cloudora is an independent, lightweight, cross-platform (Android + Windows)
personal cloud file manager that will use **your own Telegram account** as its
storage. It is **not** made by, affiliated with, or endorsed by Telegram.

> **Status: Phase 0 + Phase 1 (foundation and Telegram sign-in).**
> You can sign in to Telegram. **File features do not exist yet**: no folders,
> uploads, downloads or file lists. The app says so on screen and shows no
> fake files or storage numbers.

## What works, what was verified

| Area | Implemented | Tested here | Built in CI |
|---|---|---|---|
| Welcome + independent-client disclosure | yes | unit/widget tests written | **not run yet** |
| Phone → code → two-step password → signed in | yes | tests written (mock gateway + fake TDLib) | **not run yet** |
| Session restore on next launch | yes | tests written | **not run yet** |
| Sign out (remote revoke + local wipe) and offline fallback | yes | tests written | **not run yet** |
| Secure session storage (random DB key in OS secure storage) | yes | adapter tests written | **not run yet** |
| English + Bangla UI | yes (Bangla needs native-speaker review) | key parity checked | **not run yet** |
| Android APK / Windows ZIP build | workflows written | – | **not run yet** |
| Real Telegram login | code written | **never run against real Telegram** | – |

"Tests written" means they exist in `test/`. They were **not executed** in the
authoring environment (no Flutter SDK reachable there). The first GitHub
Actions run is the first real execution; expect to fix a few compile or format
issues. See `docs/TESTING.md` and `CHANGELOG.md`.

## Requirements

- A Telegram account and your own **api_id / api_hash** from
  <https://my.telegram.org> (API development tools). Telegram's terms require
  every app to use its own.
- No local build tools. Everything compiles on GitHub Actions
  (Flutter 3.41.9, TDLib 1.8.69 built from source; see `native/pins.env`).

## Getting started (no local builds)

1. Put the project in your repository and push (commands are in the delivery
   notes / `docs/RELEASE.md`).
2. Open **Actions** on GitHub. Three workflows run: **CI**, **Android**,
   **Windows**.
3. Download artifacts from the finished run: `cloudora-android-apk`,
   `cloudora-windows-x64`.
4. By default builds contain **no Telegram credentials**, so the app opens on
   a "credentials missing" screen. To get a build that can sign in, add
   repository secrets `APP_API_ID` and `APP_API_HASH`, then run the
   workflow manually (**Run workflow → embed_credentials**).
   **Do this only in a private repository**: anyone who can download the
   artifact can extract the api_hash from it.

Windows: extract the ZIP completely and run `cloudora.exe` (keep all files
together). Android: install the APK (it is debug-signed, for testing only).

## Known limitations

- Phase 0+1 only: sign-in, no files. Android builds are arm64 only.
- Theme/language are not saved between launches yet.
- Logging in with an unofficial client can put an account "under observation"
  by Telegram. Use a test account while developing.
- Sign-up for new accounts, e-mail verification and QR/other-device
  confirmation are reported as "not supported yet".
- No `pubspec.lock` is committed yet (see `docs/RELEASE.md`).
- Not production-ready. See `docs/SECURITY.md` for what is and is not protected.

## Documentation

- `docs/ARCHITECTURE.md` · `docs/TECHNOLOGY_DECISIONS.md`
- `docs/TELEGRAM_INTEGRATION.md` · `docs/SECURITY.md`
- `docs/TESTING.md` · `docs/RELEASE.md` · `CHANGELOG.md`
- File index and storage: `docs/STORAGE_MODEL.md`; transfers: `docs/TRANSFERS.md`.
- Release: `docs/INSTALL.md` · `docs/TROUBLESHOOTING.md` · `docs/PRIVACY.md` · `docs/TERMS.md` · `docs/SIGNING.md` · `docs/VERSIONING.md` · `docs/TELEGRAM_API_COMPLIANCE.md` · `docs/MANUAL_TEST_CHECKLIST.md`.

License: Apache-2.0 (see `LICENSE` and `NOTICE`). TDLib is Boost-licensed and built from source.
