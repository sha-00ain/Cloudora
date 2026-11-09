# Changelog

## Unreleased - Phases 19 and 20 (transfer queue, music player, chat actions, scheduled messages)

### Added
- **Transfer queue controls** (Drive, transfers sheet): a summary line (running / waiting / failed),
  **Retry failed** (failed and interrupted transfers; ones you cancelled are left alone) and
  **Cancel all**.
- **Music player** (Drive -> More menu): plays the Drive's audio files in name order with
  previous / next, shuffle, repeat (off / all / one) and automatic move to the next track. Each
  track is opened the same way as a normal preview (streamed or cached), the previous one is released.
- **Chat actions** (Cloudora): long-press a chat to **mute** (1 hour, 8 hours, 2 days, until unmuted)
  or **unmute**, and **pin / unpin**. The chat's other notification settings are kept. Telegram's own
  limit on pinned chats applies and is explained when it refuses.
- **Scheduled messages** (Cloudora): the clock button next to Send picks a date and time; the message
  is scheduled in Telegram itself, so it is sent even when the app is closed. The "scheduled" button
  in the chat header lists the pending messages and can delete them. Times from one minute to one
  year ahead are accepted.

### Not in this release
- Playlists you build yourself and background playback (the player stops when you leave the page).
- Scheduling files or photos, and "send when online" messages (text only).
- Notification sounds and custom sound profiles per chat; no push notifications exist in this app.

## Unreleased - Phases 17 and 18 (Telegram-style Profile and Settings, security, chat folders, Drive tools)

### Added
- **Profile** now looks like Telegram's: large avatar, name, status, **Set photo / Edit info /
  Settings** buttons, and a card with phone, bio and username. Edit info changes name, bio and
  username through the official API; the photo is picked from the device.
- **Settings** page (Cloudora): grouped rows with coloured icons - Account, Appearance, Privacy and
  security, Devices, Data and storage, Backup, Language, About. Bottom tabs of the full app follow
  the screenshot order: Chats, Contacts, Drive, Settings, Profile. Cloudora Drive keeps Gallery,
  Drive, Profile (Settings inside Profile).
- **Privacy and security**: more of Telegram's own privacy options (phone number, find me by number,
  last seen, profile photo, bio, birthday, forwarded-message link, calls, peer-to-peer, group
  invites), **two-step verification** (set / change / remove the password), **Devices** (active
  sessions, end one or all others), **Blocked users** (list, unblock) and an **app passcode lock**.
- **App passcode lock** (4-8 digits, auto-lock timeouts, lock-out after repeated wrong tries). It
  protects the app screen on this device only; it does not protect the Telegram account and is not
  biometric.
- **Chat folders** (Cloudora): your Telegram folders appear as chips above the chat list (read-only;
  create and edit them in the official app).
- **Drive tools** (Drive -> More menu and selection menu):
  - *Duplicate finder*: groups files with the same name and size, keeps the oldest, moves the extras
    to the local trash after a confirmation. Contents are not compared.
  - *Rename files* (select files -> menu): find and replace, prefix / suffix, numbering, with a live
    preview that blocks name clashes and invalid names.
  - *Storage analytics*: totals, by type, biggest folders, largest files, trash size. Calculated
    from the local index; nothing is downloaded.

### Fixed
- **Multi-account key isolation** (found in review before release): every account now has its own database-key entry in secure
  storage and signing out deletes only that account's key. Before, accounts shared one entry and a
  sign-out could have removed the key of all of them.

### Not in this release
- Several storage channels (still on docs/ROADMAP.md).
- Notifications page (needs push / background service), editing chat folders, biometric unlock,
  background backup on Android.
- Hidden online status / typing / read receipts, ghost mode, self-destruct retention: not built
  (Telegram API Terms).

## Unreleased - Phases 15 and 16 (platform sizes, privacy, accounts, Gallery)

### Added
- **Cloudora Drive: Gallery tab** (a Google Photos-style view that uses your Telegram cloud).
  Bottom tabs are now **Gallery, Drive, Profile**; **Settings is inside Profile**. The Gallery shows
  the photos and videos of the phone (Android: DCIM, Pictures, Movies; Windows: Pictures, Videos)
  grouped by day, with a cloud tick on items that are backed up, "On this day" memories, filters
  (photos, videos, favorites, not backed up), search (name, folder, date), albums (device folders),
  long-press to select and **Back up**, an **auto backup** switch, a full-screen viewer (swipe,
  pinch to zoom, video playback, favorite, details) and a "Only in the cloud" section for backed-up
  photos that are no longer on the device. See docs/GALLERY.md for what is not included.
- **Privacy and security page** (Settings): Telegram's own settings for last seen and online,
  profile photo, phone number, group invites and calls (Everybody / My contacts / Nobody). They are
  saved in your Telegram account through the official API. Existing per-user exceptions are kept.
- **Multiple accounts** (both apps): Profile lists the accounts, one tap to switch, "Add account"
  (up to 5). Each account has its own Telegram data, index and backup settings. The first account
  keeps its existing folders, so updating moves nothing. See docs/ACCOUNTS.md.

### Changed
- Buttons, list rows and Drive cards follow the platform: touch-sized on Android, compact on
  Windows (decided by the platform, not by window width).
- Signing out with several accounts continues in the next account.

### Not in this release
- Several storage channels (Drive). It changes how the index treats remote files, so it needs its
  own careful phase; it is still on docs/ROADMAP.md.
- Hiding online status / typing / read receipts as an app feature (against Telegram's API Terms).
  The official Privacy page above is the supported way.

## Phase 14 (own identity, modern home, navigation, easier login)

### Added
- **Cloudora has its own identity**: indigo/pink theme and a chat-cloud mark (Cloudora Drive keeps
  teal and the cloud mark), its own welcome screen with **Log in** and **Sign up**, own tagline.
- **Login without typing a code**: "Log in with QR code" (scan with Telegram on another device).
  Also the e-mail steps Telegram may ask for (address, then the code e-mailed) and **sign-up** for
  numbers that have no Telegram account (name step). See docs/LOGIN.md for what is not possible.
- **Drive home** redesigned: a row of recent-file previews on top, then the categories as
  equal-size cards (same size on phone and desktop; only the number of columns changes).
- **Navigation**: Cloudora = Chats, Contacts, Drive, Profile, Settings (Drive opens first for
  Cloudora Drive: Drive, Profile, Settings). Contacts tab opens private chats.
- **Profile** shows your Telegram profile photo, name, username and number.
- **Settings** is grouped (Appearance, Backup and storage, Privacy and about) and gained
  true-black (AMOLED) dark theme, text size, and a shortcut to Auto backup.

### Changed
- The "Account" tab is now "Profile"; the "Files" tab is now "Drive".

### Not in this phase (next)
- Multiple accounts with quick switching; optional extra storage channels. Both change where
  account data is stored, so they get their own phase (see docs/ROADMAP.md).

## Phase 13 (two apps, Drive home, auto backup, chat extras)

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
