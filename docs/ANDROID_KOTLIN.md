# Android client (Kotlin, native)

A small native Android Cloudora next to the Flutter one. Goal: tiny APK, fast start, little RAM. It shares the design, themes and strings with the Windows (Rust) client.

## Why it is light

- Only one library: `androidx.recyclerview`. No Compose, no AppCompat, no Material components, no image or network library.
- Screens are built in code (no XML inflation); lists are virtualised (`RecyclerView`).
- TDLib runs through a 100-line JNI bridge (`cpp/tdjni.cpp`) over the same `libtdjson.so` the Flutter build uses. `org.json` (part of Android) handles JSON.
- Message and file databases are off. Memory holds the chat list and at most 200 messages of the open chat. Images are decoded with `inSampleSize` into a 12 MB byte-bounded cache.
- R8 minify + resource shrinking, arm64-v8a only.

## Layout

| Path | What |
| --- | --- |
| `kotlin-android/app/src/main/cpp` | JNI bridge (CMake) |
| `.../Td.kt` | TDLib client, request/reply matching |
| `.../Model.kt` | `Store`: chat list, open chat, files, status, search results |
| `.../Session.kt` | Login state machine, history, details, sending, downloads, notifications trigger |
| `.../Screens.kt` | Login, chat list, conversation, settings (programmatic views) |
| `.../MainActivity.kt` | Navigation, insets, attachments, notifications |
| `.../Themes.kt` | Generated from `rust/core/src/theme.rs` (7 themes) |
| `res/values*/strings.xml` | Generated from `rust/core/src/i18n.rs` (English, Bangla) |

If you change `theme.rs` or `i18n.rs`, regenerate `Themes.kt` and the two `strings.xml` files so both clients stay identical.

## Build

CI: Actions -> **Android (Kotlin)** -> Run workflow. It builds TDLib (cached), copies `libtdjson.so` into `jniLibs`, installs Gradle 8.10.2 and runs `assembleRelease`. Tick `embed_credentials` only in a private repository. The APK is signed with the debug key so it installs for testing; a store release needs your keystore.

Package id: `com.cloudora.lite` (installs next to the Flutter app).

## What works (written, never compiled by the author)

Phone/code/2FA login; chat list with avatars, unread badges, search; conversation with day separators, inline photos, file/video/voice cards (open with the system app), stickers as emoji, captions; send text, photos, files; in-chat search; header status/member count and info (username, phone, bio/description); settings (theme, language, notifications, Enter to send); local notifications for other chats while the app is running; 7 themes; English and Bangla.

## Not done

- QR login (pointless on the phone itself).
- Notifications when the app is closed: Telegram's push goes to Telegram's own FCM key, so a third-party client needs its own relay (see `docs/NOTIFICATIONS.md`). A foreground "stay connected" service is the alternative.
- Calls, Drive/backup (paused), animated stickers, in-app voice playback, replies/forwarding/reactions/editing, link previews, multi-account.

## Verification status

Nothing here was compiled: the build sandbox cannot reach Maven or Google's Android repository. Expect compile errors on the first CI run; fix them from the log.
