# Third-party notices

Cloudora bundles or links the following. Full licence texts are in each project's repository;
the Dart/Flutter package list with detected licences is produced by CI (`license-report` artifact).

| Component | Used for | Licence (per upstream) |
|---|---|---|
| Flutter and Dart SDK | UI framework | BSD-3-Clause |
| TDLib (Telegram Database Library), pinned commit in `native/pins.env` | Telegram client | Boost Software License 1.0 |
| OpenSSL 3.x (via vcpkg on Windows, built with TDLib on Android) | TLS and crypto for TDLib | Apache-2.0 |
| zlib | compression for TDLib | zlib licence |
| SQLite (via `sqlite3` package) | local index | Public domain |
| Dart packages: ffi, path, path_provider, flutter_secure_storage, file_picker, desktop_drop, open_filex, media_kit (+ video, libs_video), pdfrx, intl, sqlite3 | various | see CI `license-report` |
| libmpv and FFmpeg (native player inside `media_kit_libs_video`) | video/audio playback | Believed LGPL-2.1+ (the package's `video` builds avoid GPL components). **Not yet verified against the exact binaries CI downloads: confirm before a public release** and keep the LGPL notice and a way to relink |
| PDFium (via `pdfrx`) | PDF viewer | BSD-3-Clause / Apache-2.0 (per upstream) |
| `archive` (Dart package) | ZIP extract / compress | MIT |
| `connectivity_plus` (Dart package) | Wi-Fi only transfers | BSD-3-Clause |
| `record` (Dart package) | voice messages (Android) | BSD-3-Clause |
| `local_auth` (Dart package) | fingerprint / face unlock (Android) | BSD-3-Clause |
| `flutter_tts` (Dart package) | read aloud (system voice) | MIT |
| `pdf` (Dart package) | chat export to PDF | Apache-2.0 |
| `geolocator` (Dart package) | share / live location | MIT |
| `url_launcher` (Dart package) | open Telegram links | BSD-3-Clause |
| `cryptography` (Dart package) | vault encryption (AES-GCM, PBKDF2) | Apache-2.0 (per package metadata; the licence report in CI re-checks it) |
| tgcalls + tg_owt (bundled only when built with `with_calls`) | voice calls engine, in `libcloudora_calls.so` | tgcalls LGPL-3.0 (kept as a separate, replaceable library; source: github.com/TelegramMessenger/tgcalls at the commit in `native/pins.env`); tg_owt BSD-3-Clause; OpenSSL Apache-2.0; Opus BSD-3-Clause; libvpx BSD-3-Clause; FFmpeg (h264 decoder only, built LGPL-2.1+ configuration, no GPL parts) LGPL-2.1+. See `docs/CALLS.md` |
| Microsoft Visual C++ runtime (Windows ZIP) | C++ runtime | Microsoft redistributable terms |

Telegram is a trademark of its owner; Cloudora is not affiliated with it.
