# Changelog

## Unreleased - Phase 2 (file index and virtual folders)

### Added
- Local SQLite index (`sqlite3`), schema v1 with versioned migrations.
- Folder and file repositories: create/rename/move/remove folders (two
  removal modes), file rename/move/trash/restore, cycle and name-clash checks.
- Read-only Telegram listing of the private "Cloudora" channel; explicit
  channel creation and adoption.
- Reconciler (new / updated / missing / restored) that never deletes locally
  or remotely; folder layout export/import (JSON, versioned).
- `docs/STORAGE_MODEL.md`; index is wiped on sign-out.
- Tests for database, repositories, reconciler, snapshots, remote source.

### Fixed
- Windows CI: API-set DLLs (`api-ms-win-crt-*`) are no longer reported as
  missing; VC++ runtime must be bundled; zlib pattern corrected.

## 0.1.0 (Phase 0 + Phase 1) - unreleased

### Added
- Flutter project `cloudora`, Android + Windows, shared codebase.
- Design tokens (deep-teal palette, spacing, radii), responsive shell
  (navigation rail ≥ 840 px, bottom bar below).
- English and Bangla localization (91 strings, ARB files).
- Telegram sign-in through TDLib 1.8.69 (own thin FFI layer over `libtdjson`):
  phone number, login code, resend, two-step password, session restore,
  sign out (remote revoke + local wipe, offline fallback), session-ended
  handling, flood-wait and error mapping, "use a different number".
- Session protection: TDLib database encrypted with a random 32-byte key kept
  in `flutter_secure_storage` (Android Keystore / Windows DPAPI).
- GitHub Actions: `CI`, `Android`, `Windows`; TDLib built from a pinned commit
  (`native/pins.env`); APK/ZIP content verification; secret scan; licence report.
- Unit and widget tests with a fake TDLib server; opt-in live test.
- Documentation set under `docs/`.

### Not implemented (by design, later phases)
Virtual folders, uploads/downloads, transfer queue, search, previews, trash.

### Verification status
Nothing was compiled or executed in the authoring environment. Static checks
done: bracket/import structure of all Dart files, ARB key parity, shell and
Python syntax, secret scan. **CI has not run.**
