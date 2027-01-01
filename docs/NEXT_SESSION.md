# Next session: items left partial or for later

Collected from `TELEGRAM_FEATURE_PARITY.md`, `CALLS.md`, `FEATURE_COVERAGE.md`, `ROADMAP.md` and the chat so far
(after Phase 35x). Plan: build these together in one round, then deliver one zip.

## A. Must be verified first (written, never run)
1. **Native call engine** (Android + Windows, `with_calls`): builds are being fixed step by step; Windows is at the link step (35x). After a green build: two-device test (ringing, audio both ways, mute, speaker, hang up, emoji match, background notification).
2. **Windows native extras never run**: webcam self-view (Media Foundation), system-audio share (WASAPI loopback), window picker. Needs a real Windows test.
3. **Group calls / group video / screen share** (tgcalls group engine): same status, untested.
4. Video thumbnails (media_kit frame grab), Vault lock (PIN / pattern / fingerprint), owner "Restrict saving content" switch: written in 35v without a compiler or device.

## B. Partial, to finish
5. ~~**Business per-chat recipient lists**~~ DONE in 35y (unverified) (greeting / away / chatbot for chosen chats): needs a chat picker and model changes.
6. **H.264 for screen share**: only VP8 is built (CALLS.md).
7. **Call push** (ringing while the app is closed).
8. ~~DONE/decided 35y~~ **Background backup on Android** (foreground service already exists; WorkManager would need a 2nd TDLib in a background isolate: not built); Windows already has background backup.
9. ~~DONE 35y (new uploads only; old files unchanged)~~ **Drive video thumbnails for cloud-only files**: gallery videos have frames now; Drive videos not yet downloaded still show an icon (idea: make a thumbnail when uploading and send it with the file).
10. **Phone layout**: Drive ☰ side panel exists only on wide windows; phones keep the category chips. Optional: slide-in panel on phones too.
11. ~~DONE 35y~~ Small text fix: Vault lock mismatch message reuses "The passwords do not match" (reword for PIN / pattern).
12. ~~DONE 35y~~ Obfuscate the embedded API hash in release builds (promised, not done). The Release workflow and the public-repo guard are done.

## C. "Later" in the docs (large or needs a decision; check each against the code first, `FEATURE_COVERAGE.md` is older than some phases)
13. Mini apps (needs an embedded web view), inline bots, bot payments.
14. Stories: viewing exists (bar); posting / story privacy: check.
15. Secret chats: listed with a marker; full E2E chat flow and screenshot notice: check.
16. Join requests DONE 35y. Still open: channel / group statistics, comments, group bots.
17. Text-to-voice (platform speech). Private keyboard mode DONE in 35y.
18. Disappearing / one-time media: photos done in normal private chats; one-time view and video: check.
19. Universal inbox across all accounts, parental control / screen time, emergency contact, manage connected websites, login e-mail.
20. Scheduled folder automation (rules run on request only); QR sharing of links; multi-bot storage (not done on purpose).

## D. Blocked or deliberately not built (do not plan)
- **Blocked** (no API): watching other people's RTMP streams, passkeys, custom MTProto server / VMess / Shadowsocks, raising the 2 GB limit, server-side counts.
- **Deliberately not built**: bypassing protected content / forwarding restrictions, faking Premium (badges, emoji status, custom emoji).
- **Not planned (Telegram API terms)**: ghost mode, hidden online / typing status, keeping self-destructing messages.
- Needs a server (not planned for the light client): expiring or password links, webhooks, team workspace, admin dashboard, collaborative editing, clipboard sync, outside AI services.

## E. Owner tasks (not code)
- Android signing keystore (APK signing in Release), libmpv / FFmpeg / PDFium licence review, native Bangla review.
- Set `APP_API_ID` / `APP_API_HASH` secrets (done), run Release with `embed_credentials`.


## Status after 35z2
Done: connected websites, chat statistics page, view-once video, join requests. Verified present already: text-to-voice, QR share, secret chats, bot web-app links.
Still open: story posting (needs media picker + privacy UI + active-period choice), comments/group bots, scheduled folder automation.
Not possible / not a Telegram feature: emergency contact, parental control, universal inbox (no TDLib API; a local-only version would be fake).


## Status after 35z3
Done (unverified, written without a compiler): story posting, channel comments, group bots, backup schedule, parental control and SOS (local), unread per account, Android background notifications + stay-connected, Windows H.264 screen share preference.
Not done: killed-app push (needs Firebase + a cold-start TDLib; steps in the chat), Windows system notifications, true cross-account inbox (only one account is connected at a time), mini apps inside the app (links open in the browser), scheduled folder automation beyond the backup window.


## Added after 35z3 (same zip)
Mini apps in WebView, bot inline keyboards, inline bots, Stars payments, Windows toasts, call notifications, stay-connected default on.
Still open: bot reply keyboards (custom keyboards), Mini App features beyond the basic bridge (cloud storage, biometrics, sensors, popups), card-token payment providers, shipping/order-info forms, killed-app push (Firebase).
New dependencies to watch in the first CI log: local_notifier, webview_flutter, webview_windows.

## 35z5
Mini-app popups, cloud storage, biometrics, sensors added (unverified, not compiled). Orientation is tilt-from-gravity only (no compass). Still open: killed-app push, bot reply keyboards, card-token payments, phone drawer panel, mini-app location/contact/file-download.

35z5b: mini-app location/phone/download/share-to-story and the story viewer added (unverified). Story link sticker may need Premium; falls back to a plain story.

35z6: reply keyboards, invoices, prepared messages, emoji status, fullscreen. Not built: killed-app push (Telegram needs its own FCM key; the only route is a web-push relay, see docs/NOTIFICATIONS.md), web_app_switch_inline_query, card-token payment forms, request_poll/request_user/request_chat keyboard keys.

35z10: Photos-style front page for the Drive edition (see CHANGELOG). Not yet matched to the screenshots: Drive tab still shows the old Files header under the new top bar; 'Albums' (cloud albums), Create > Album/Collage and Trash pin open Drive trash only.

## 35z11 - Rust client
- `rust/core` was compiled and tested in the sandbox (28 tests, clippy clean). `rust/app` (Slint UI, `main.rs`) was NOT compiled: crates.io is not reachable from the sandbox. Expect compile errors on the first CI run of "Rust client"; fix from the log.
- Second pass added media, search, info, settings, themes, QR, notifications, Bangla (see CHANGELOG). Still missing: calls (needs the native tgcalls engine wired through a C ABI), Drive/backup (paused by the owner), animated/static sticker images, voice playback inside the app, forwarding/replies/reactions/editing, link previews, multi-account, Android.
- QR encoder passes spec vectors but has never been scanned: test with a phone first.

## 35z13 - Kotlin Android
- `kotlin-android/` was never compiled (Maven/Google repos are unreachable from the sandbox). First run of "Android (Kotlin)" will likely report errors; fix from the log.
- Regenerate `Themes.kt` / `strings.xml` from `rust/core/src/{theme,i18n}.rs` when those change.
- Missing: closed-app notifications, calls, Drive, animated stickers, voice playback, replies/forward/reactions/edit, multi-account.

## 35z14
Phases 1–2 done (see CHANGELOG). Remaining: 3 media viewer/voice, 4 notifications/background, 5 calls, 6 stories/polls, 7 privacy/sessions/multi-account, 8 Drive (paused), 9 release. Android: own profile, Copy action. Copy is not offered on Windows (no clipboard API without an extra crate).

## 35z15
Phases 3, 4, 6, 7, 9 delivered (see CHANGELOG). Remaining: 5 calls (native engine), 8 Drive (paused), plus: Windows tray, animated stickers/GIF, stories, multi-account, own profile on Android, link previews, 2FA management. Owner tasks: Android keystore secrets, licence review, Bangla review, camera-scan the QR, run both workflows and send logs.
