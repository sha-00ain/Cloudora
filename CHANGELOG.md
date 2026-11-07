# Changelog

## Unreleased - Phase 13 (two apps, Drive home, auto backup, chat extras)

### Fixed
- CI now builds BOTH apps on every run and in the release workflow: Cloudora Drive
  (`com.cloudora.drive`, artifacts `cloudora-drive-*`) and Cloudora = Drive + Chat
  (`com.cloudora.app`, artifacts `cloudora-full-*`). Before, only Drive was built unless the
  `edition` input was chosen by hand. Release assets are `Cloudora-Drive-<v>-...` and `Cloudora-<v>-...`.

### Added
- Drive home screen: storage summary, category cards (Images, Videos, Audio, Documents, Archives,
  Starred, Recent, Large, Downloads, Trash) with counts, recent files and folders. "Home" and
  "All files" are separate entries.
- Auto backup (both apps): choose folders (camera/pictures presets on Android, any folder on
  Windows); new or changed files are queued into `Backups/<folder>/...`. Runs while the app is
  open, when it returns to the foreground and every 10 minutes. Never deletes anything. Android
  asks for photo/video access when you switch it on.
- Cloudora (Drive + Chat): Save to Drive from a chat file (goes to `From chat`), edit your own
  text messages, search inside a chat.
- Not built, on purpose: ghost mode, hiding typing/online status and keeping self-destructing
  content are forbidden by Telegram's API Terms (section 1.4); see docs/CHAT.md.

## Phase 11 + 12 (chat client, `full` edition only)

### Added
- Chats tab in the `full` edition (Cloudora, `com.cloudora.app`): chat list with search, unread badges
  and mute icons; conversation view with date headings, replies, copy, delete-own-message (for everyone,
  with confirmation), text and file sending, read-only channels, load-older on scroll.
- Photos and videos show Telegram's small previews; tapping opens a photo viewer, the in-app video/audio
  player or the system app (files are downloaded first; streaming stays a Drive feature).
- Chat avatars, Saved Messages, wide-screen list + conversation layout.
- The Cloudora storage channel is never listed, so the drive cannot be edited or deleted from chat.
- CI: `edition` input (drive/full) for the Android and Windows workflows; `full` artifacts are named
  `cloudora-full-*`. The Drive build is unchanged.
- Not built on purpose: ghost mode, deleted-message retention and protected-content bypass
  (see docs/CHAT.md).

## Phase 10 (sharing)

### Added
- Share / forward files and whole folders from the drive to people, groups or Saved Messages, from
  a file, a folder, a batch selection or the viewer. Sent as caption-less copies (docs/FILE_MANAGEMENT.md).

## 0.8.0 - Phase 8 and 9 (Drive viewer, editions, licence)

### Added (Phase 9)
- Editions: `AppEdition` (Drive / full), Android id `com.cloudora.drive`, per-edition names and Windows
  data folder (docs/EDITIONS.md). The `full` edition is refused until the chat section exists.
- Licence changed from MIT to Apache-2.0 (`LICENSE`, `NOTICE`); notices for libmpv/FFmpeg and PDFium.
- Version 0.8.0+8 and release notes.

## Phase 8 (Drive viewer)

### Added
- In-app preview: video and audio stream while downloading (local loopback server over
  TDLib `downloadFile` offsets); PDF viewer; Office files open in the system app.
- Thumbnails (Telegram's own small previews) for images and videos in list and grid.
- Previous / Next (PageUp / PageDown) and a Details dialog in the viewer.

### Fixed
- After a restart TDLib may not know the storage chat yet: lookups now load the chat lists and retry; "Find an existing channel" also scans the chat list and archive.
- Viewer shows the technical reason when a preview fails, and a spinner while buffering.
- Videos/audio uploaded as plain documents (they previously failed with "Unexpected sent message").
- Windows opens documents with the shell's own "open"; player errors are shown on screen.
- Empty state and trash hint no longer overflow at large text sizes.

## 0.7.0 - Phase 7 (release readiness)

### Added
- Release workflow (manual): consistency gate, CI-green gate, Android signing with apksigner,
  SHA256SUMS, optional DRAFT GitHub Release. Nothing is published automatically.
- Original app icon (Android and Windows overlay).
- Version bumped to 0.7.0+7; Android verification of versionName/versionCode/non-debuggable.
- Docs: PRIVACY, TERMS, TELEGRAM_API_COMPLIANCE, SIGNING, VERSIONING, IDENTITY, INSTALL,
  TROUBLESHOOTING, THIRD_PARTY_NOTICES, releases/v0.7.0.

## Unreleased - Phase 6 (reliability, security, performance)

### Added
- Database recovery (quarantine + rebuild) with a one-time notice.
- Index bound to the signed-in Telegram account; cleared when another account signs in.
- Large-index test (20,000 files) printing measured timings.
- `docs/PHASE6_RELIABILITY_SECURITY.md`: threat model review, session storage review,
  dependency audit (nothing removed), performance method.

### Fixed
- Uploads from collection/tag/search views go to the top level, not a hidden folder.

## Unreleased - Phase 5 (advanced UX and platform polish)

### Added
- Android share sheet (native MainActivity overlay + `cloudora/share` channel).
- Windows drag-and-drop (`desktop_drop` ^0.5.0).
- Keyboard shortcuts and a shortcut list (F1).
- Offline/connecting/refresh-failed banners; auto-refresh on reconnect.
- Storage and cache dialog (TDLib cache size and clear).
- Theme and language are now remembered; high-contrast themes.
- Error state with retry, loading text, floating snack bars.
- Layout tests at six window sizes and 200 % text; ~40 new strings (en/bn).
- `docs/PHASE5_PLATFORM_FEATURES.md`, `docs/MANUAL_TEST_CHECKLIST.md`.

## Unreleased - Phase 4 (drive-quality file management)

### Added
- Search over file names and tags (literal, case-insensitive) across all folders.
- Sort (name, size, date added, type, recently used), type filter, starred filter,
  list/grid view.
- Starred files, tags (create, rename, delete, assign), Recent (30 days).
- Smart collections: Starred, Recent, Images, Documents, Videos, Audio, Archives,
  Large (>= 100 MiB), Downloaded, Missing on Telegram, Trash.
- Multi-select with batch star, tag, move, download, trash, restore.
- Previews: images up to 25 MB, text up to 256 KB; anything else offers download.
- Trash semantics: trash/restore are local; "Delete forever" removes the
  Telegram message, only for trashed files, only after confirmation, in chunks
  of 100, and the local row is dropped only after Telegram confirmed.
- Responsive layout: side panel from 840 px, chips row below.
- DB schema v3 (starred, last_opened_at, tags, file_tags). Tapping a file now
  opens the preview; download is in the preview and the menu.
- Not included: starred/tags in the index snapshot export (planned).

## Unreleased - Phase 3 (uploads, downloads, transfers)

### Added
- Files tab: folder browser, create/rename/remove folders, file rename and
  trash, refresh from Telegram, storage-channel setup, transfers sheet.
- Transfer manager: persisted queue (DB schema v2), 2 concurrent transfers,
  duplicate protection, cancel, retry, automatic retry for network/flood-wait,
  restart recovery (interrupted), `.part` + rename downloads, safe disk names.
- TDLib backend: `sendMessage` upload from a local path, `downloadFile`
  with progress, cancel, cache clean-up.
- New dependencies: `file_picker` ^10.3.7. 36+ new tests (manager, backend,
  repository, controller, widgets). `docs/TRANSFERS.md`.

### Changed
- Home tabs: the Files tab stays alive while another tab is shown.
- Welcome text no longer says files are unavailable.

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
