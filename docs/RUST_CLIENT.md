# Rust client (Windows desktop)

A second, much smaller Cloudora client for Windows, written in Rust. It talks to the same TDLib (`tdjson.dll`, built by `scripts/native/build_tdlib_windows.ps1`) and does not share code with the Flutter app.

## Layout

| Path | What |
| --- | --- |
| `rust/core` | Dependency-free library: `json`, `transport` (loads TDLib), `client` (request/reply), `auth`, `model` (chat list + open chat), `session` (glue, worker threads), `config`, `timefmt`. |
| `rust/app` | The window: Slint UI (`ui/app.slint`) + `src/main.rs`. Software renderer, so no GPU context or driver is needed. |

## Why it is light

- Core has zero third-party crates; only the UI pulls in Slint.
- Software rendering, `opt-level = "s"`, LTO, `panic = "abort"`, stripped.
- TDLib runs with the message and file databases off. The app keeps only the chat list and the 200 newest messages of the open chat in memory. Updates are batched, one redraw per burst.
- No background services; two threads besides TDLib's own (session and UI events).

## Build

CI: Actions -> **Rust client** -> Run workflow. Tick `embed_credentials` only in a private repository. The artifact is `Cloudora-rust-windows-x64.zip` (exe + TDLib DLLs).

Local development needs `tdjson.dll` next to the exe and your own credentials in the environment:

    set CLOUDORA_API_ID=...
    set CLOUDORA_API_HASH=...
    cd rust\app && cargo run --release

Credentials are never stored in the source tree. Without them the app shows an explanatory message.

## Data and security

- Data lives in `%APPDATA%\Cloudora` (TDLib database encrypted with a random 256-bit key in `db.key`).
- `db.key` is a plain file in the same folder. It keeps the database from being read by tools that lack the key file but is not a substitute for OS-level protection (Windows DPAPI is a planned improvement).

## Verification status

- `rust/core`: compiled, unit-tested and clippy-clean on Linux. Windows-only code (`LoadLibraryW`, `GetTimeZoneInformation`, `RtlGenRandom`) is untested until the first Windows CI run.
- `rust/app`: not compiled by the author. The first CI run may report errors in `app.slint` or `main.rs`.

## What works (written; UI untested)

Login by phone, code, 2FA or QR. Chat list with avatars, unread badges and search. Conversation with day separators, inline photos, file/video/voice cards (open with the default app), stickers as emoji, captions. Send text, photos and files. In-chat search. Header with online/last seen or member count; info panel with username, phone and bio/description. Settings: theme, language (English/Bangla), notifications, Enter to send. Windows toast notifications for chats that are not open.

## Themes

`rust/core/src/theme.rs`: Telegram Day, Telegram Night, and Cloudora's own Aurora, Ocean, Forest, Sunset, Graphite. A unit test enforces readable contrast for every text/background pair. Adding a theme is one entry in `THEMES`.

## Not done yet

Calls, Drive/backup (paused), animated stickers, in-app voice playback, replies/forwarding/reactions/editing, link previews, multi-account, Android.

## Known limits

- QR code: the encoder is checked against published spec values but has not been scanned by a camera.
- The Bangla text is machine-written; have a native speaker review it.
- Notifications spawn PowerShell once per toast (no extra crates); a native tray/toast integration would be lighter.
- Photos are decoded into memory (8 at a time); large albums reload thumbnails as you scroll.
