# Phase 5: platform features and polish

## Android share sheet
`scripts/ci/generate_platforms.sh android` adds `SEND` / `SEND_MULTIPLE` intent
filters to the generated manifest and replaces the generated `MainActivity` with
`scripts/android/MainActivity.kt`. Shared items are copied into the app cache on a
background thread (copies older than 3 days are pruned), and the plain paths go to
Dart over the `cloudora/share` channel (`lib/features/files/share_intake.dart`),
where they are uploaded into the folder currently open. No third-party plugin.
Only streams (files, images, ...) are handled; shared plain text is ignored.
*Unverified:* the Kotlin code and manifest edit have not been compiled by the author.

## Windows drag and drop
`desktop_drop` ^0.5.0 wraps the Files page on Windows only (`Platform.isWindows`).
Dropped paths go to `FilesController.uploadPaths`, the same path used by the picker
and the share sheet. A highlight chip shows while dragging.

## Keyboard shortcuts (Files page)
Ctrl+F search, Ctrl+A select all, Delete trash selection, Shift+Delete delete forever
(Trash view, confirmed), Esc clear selection/search, F5 or Ctrl+R refresh, Ctrl+N new
folder, Ctrl+U upload, Alt+Up up one level, F1 list. Text fields keep their own
editing shortcuts.

## Offline behaviour
`TdlibConnectionMonitor` maps `updateConnectionState`. Offline/connecting/refresh-failed
banners keep the saved index visible and usable; regaining the connection triggers a
quiet refresh. If the first connection update was missed (it arrives before the
monitor exists), no banner is shown until the state next changes.

## Cache management
Files page menu -> "Storage and cache": `getStorageStatisticsFast` for the size,
`optimizeStorage` (size/ttl/count 0, default immunity delay, only the storage chat) to
clear. Refused while transfers run. Never touches Telegram messages or downloaded files.
*Field names of these two TDLib calls were checked against published API docs, not
against the pinned commit's schema, and not executed.*

## Settings, themes, accessibility
Theme and language persist in `settings.json` (application-support folder; no account data).
High-contrast themes are used when the OS requests them. Tooltips on icon buttons,
selected state on tiles, live-region banners, 48 px minimum targets. Layout tests run at six
window sizes with 100 % and 200 % text. No screen-reader testing has been done.
