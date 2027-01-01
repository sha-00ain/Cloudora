# Changelog

### 35z23 — obfuscated credentials, polls, links, data saver

- Credentials: builds embed API id/hash only as an obfuscated blob (`CLOUDORA_OBF`, made in CI from the `APP_API_ID`/`APP_API_HASH` secrets); nothing readable is in the repo or in `strings` of the binary. Set repository variable `EMBED_CREDENTIALS=false` to disable. Obfuscation is hardening, not absolute secrecy.
- Both clients: create polls/quizzes (`Question | a | *right`), copy message link, delete contact, data saver (photos on tap), hide stories bar.
- Windows: start hidden in tray. Android: fingerprint/face unlock (optional, with PIN), receive shared images.

### 35z22 — CI fixes, Flutter removed, auto builds

- Fix (Android): `Store.chats` was private but used by the UI and session.
- Fix (Windows): tray needs the `Win32_Graphics_Gdi` feature of `windows-sys`; `viewport-width` -> `content-width`.
- Flutter app and its workflows removed (run `bash scripts/remove_flutter.sh` once). Rust and Android builds now start on every push; credentials are embedded only when the repository variable `EMBED_CREDENTIALS` is `true` (or the manual input is ticked).

### 35z21 — tray, voice, accounts, stories, add-ons

- Windows tray icon (Win32 via `windows-sys` bindings, no runtime crate); closing the window hides to tray when "background" is on. Menu: Open / Quit.
- Accounts (both clients): add/switch/remove from More settings. One TDLib instance at a time; switching restarts into the chosen account folder, so unused accounts cost no RAM.
- Stories (both): chips above the chat list; tap shows the next unseen story (photo in the viewer, video in the system player) and marks it seen.
- Voice messages on Windows: recording with the system MCI recorder; encoding to OGG/Opus by the small optional "voice" add-on (`opusenc.exe`).
- Add-on manager (Windows): More settings -> Add-ons downloads, SHA-256-verifies and unpacks add-ons listed in `modules/modules.txt`. Build the voice add-on with the "Build add-ons" workflow, upload the zip to a release, add the printed line to `modules/modules.txt`.
- Fix: secret chats were disabled in TDLib parameters (`use_secret_chats`); now on in both clients.
- Calls are NOT built: they need a native WebRTC/tgcalls engine that cannot be produced or tested here. The add-on manager is the place it would plug in.
- Core tests 93.

### 35z20 — secret chats, Windows multi-select

- Secret chats (both clients): new secret chat from your contacts; TDLib does the end-to-end encryption, chats are marked 🔒.
- Windows: multi-select through the right-click menu (Select, then delete or forward the selected messages).
- Decided not to build (against the small/light/low-RAM goal or no OS decoder): multi-account (a second TDLib instance doubles RAM), calls (needs a native WebRTC engine), Lottie stickers, stories, forum topics and comments, widgets, tray, Windows voice recording (Telegram needs OGG/Opus, which Windows cannot record without a codec library).

### 35z19 — animations with system decoders, admin, albums, custom accent

- Animated stickers / GIFs. Windows: GIF and animated WebP via the `image` crate (two newest animated messages play, others show a still frame, frames scaled to 240 px); MP4/WebM via Windows Media Foundation (`--features mf`, workflow input `media_foundation`, default on). Android: `ImageDecoder`/`AnimatedImageDrawable` (Android 9+), MP4/WebM thumbnail + tap for a looping `VideoView`. TGS (Lottie) stickers have no system decoder and stay an emoji.
- Albums (multi-photo send, both clients), set profile photo (both), remove member (admin, both), own accent colour (both), Android multi-select (forward / delete many).
- Core tests 89.

### 35z18 — remaining feasible items

- Mark all chats read, two-step password set/change/remove, location messages shown with an OpenStreetMap link (both clients), Android jump-to-reply (tap the quote), Android APK size budget (warning only).
- Not built (need native engines or are out of scope): animated stickers/GIF, calls, tray, multi-account, secret chats, stories, admin tools, topics, comments, albums, Windows voice record, custom theme editor, language packs, widgets.

### 35z17 — all six batches (Windows + Android)

- Batch 1: pinned-message banner (both), copy/open links. Batch 2: link-preview line, translate, remind-me, emoji picker, quick replies, rich text (Android Spannable). Batch 3: members, invite link, leave, create group, edit name/bio/username, add contact, search public chats. Batch 4: proxy, auto-delete timer, chat export (HTML/JSON), PIN app lock. Batch 5: keep-deleted (this session only), mute words, message info. Batch 6: update check, autostart (Windows), crash log, Android share-to-Cloudora, exe size gate in CI.
- Core tests 88, clippy clean. UI/Kotlin not compiled here; run the workflows and paste errors.

### 35z16 — batch 1 (chat quality of life) + full backlog

- `docs/CLIENT_BACKLOG.md`: every remaining phase and every alternative-client/fork feature grouped into batches 1-6, plus what will not be built.
- Chat folders (tabs), Saved messages, send without sound (Windows bell toggle, Android long-press send), forward without author, copy text and tappable links (Android), text size and compact chat list (Windows).
- Core tests 71, clippy clean. UI/Kotlin changes not compiled here; run the workflows and paste errors.

## 35z15 — phases 3, 4, 6, 7, 9 (Windows + Android lite clients), version 0.2.0

- Media: photo viewer with zoom/pan (wheel + buttons on Windows, pinch on Android); static WebP stickers are drawn (animated ones show their emoji); Android plays voice notes in-app and records them (OGG/Opus, Android 10+, hold the mic). Windows opens voice notes in the system player.
- Connection and background: "Connecting… / Updating… / Waiting for network…" banner, unread count in the Windows title, optional Android foreground service ("Keep running in background") with its own message-notification listener.
- Polls: view results, vote, retract (single and multiple choice, live updates). Channel posts show view counts.
- Privacy and security: last seen / photo / calls / forwarded-link audience, active sessions (end one / all others), blocked users (unblock), storage use and "clear downloaded files".
- Local option "Mark messages as read when opened" (off = read quietly; Windows chat menu has "Mark as read").
- Release: Inno Setup installer + idle-memory measurement in the Rust workflow; Android release signing from repository secrets (ANDROID_KEYSTORE_B64, ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS, ANDROID_KEY_PASSWORD), debug key when absent.
- Core tests: 69 pass, clippy clean. Slint/Kotlin/Inno/Gradle changes are NOT compiled here; run the workflows and paste errors.
- Not done: calls (needs the native tgcalls engine), Windows tray icon (unverifiable Win32 FFI), Windows voice recording, animated stickers/GIF playback, stories, multi-account, Drive/backup (paused).

## 35z14 — Rust/Kotlin phases 1–2 (message actions, chat management)

- Core (tested): reply, edit, delete (me/everyone), forward, reactions, pin, mute, archive, mark unread, older history, contacts/new chat, own profile.
- Windows (Slint): right-click message/chat menus, reply/edit banner, per-chat drafts, forward picker, archived view, new-chat list, profile in settings, older-history on scroll-to-top.
- Android (Kotlin): same actions via long-press menus, archive/new chat in the top menu, older history, drafts. Own-profile view not ported yet.
- `scripts/gen/android_from_rust.py` regenerates Android strings and themes from the Rust core.
- Not compiled here (Slint/Kotlin need CI); run the Rust client and Android (Kotlin) workflows and paste errors.

## Phase 35z13 - Android client in Kotlin (start) and Rust fixes

- New **`kotlin-android/`**: a native Kotlin Android Cloudora (Views + RecyclerView, JNI to TDLib, no Compose). Same features, themes and strings as the Windows client. Manual workflow **Android (Kotlin)**. See `docs/ANDROID_KOTLIN.md`.
- Rust client: fixed the first CI build errors (`row` is a reserved Slint property, deprecated `viewport-*`, unused import on Windows). Images are now decoded by our own code (jpeg/png/webp/gif only) and shrunk to 640 px (photos) / 128 px (avatars), which also keeps AVIF/EXR/TIFF out of the binary.

### Phase 35z11 - Rust desktop client (start)

- New **`rust/`** workspace: a Windows desktop Cloudora written in Rust, aimed at a small binary and low RAM. The Flutter app is unchanged; Drive-edition work is paused.
- `rust/core` (no third-party crates): JSON, TDLib loader (`LoadLibraryW`/`dlopen`), request/reply client, login state machine, chat-list and open-chat model (only 200 messages kept in RAM), local-time formatting. 28 unit tests.
- `rust/app`: Slint UI with the software renderer (no GPU context). Phone/code/2FA login, chat list, conversation, send text, log out. Responsive: one pane under 720 px.
- New manual workflow **Rust client** (`rust.yml`): fmt, clippy `-D warnings`, tests, then the Windows build that reuses the pinned `tdjson.dll`. Reports exe and zip size.
- See `docs/RUST_CLIENT.md` for scope, verification status and what is missing.
- **Second pass (same zip):** Telegram-Desktop-style UI (menu + search column, avatars, unread badges, header with online/last-seen/member count, day separators, bubbles, info panel, settings). Photos shown inline; files, video and voice open with the default app; send photos and files. In-chat search and chat-list search. QR-code login. Windows toast notifications. English and Bangla. Seven themes: Telegram Day and Night plus five of our own (Aurora, Ocean, Forest, Sunset, Graphite), contrast-tested. Core now has 59 unit tests.

### Phase 35z3 - Later list, part 2 (continued)

- **Mini apps now run inside Cloudora** (WebView2 on Windows, system WebView on Android) with Telegram's `Telegram.WebApp` bridge: theme, main button, back button, close, links, haptics. Opened from a bot's menu button or an inline "web app" button.
- **Bot inline keyboards** under bot messages: callback, link, web app, copy and Pay buttons.
- **Inline bots**: type `@bot query` in the composer, pick a result to send it.
- **Payments**: Stars invoices can be paid in the app; providers with a hosted payment page open in the in-app browser. Card-token providers are not supported (message says so).
- **Windows system notifications** (toasts) for messages and calls, click brings the window up.
- **Incoming-call notification** on Android and Windows when the app is not in front.
- Android **"Stay connected"** is now on by default (like Telegram without Google services); Firebase push is not used.

### Phase 35z3 - Later list, part 2

- **Stories**: post a photo/video story (who sees it, 6-48 h, keep on profile). "Add story" tile in the chat list stories bar.
- **Channel comments**: "N comments" under channel posts opens the discussion thread.
- **Group bots**: "Add a bot" in group info (optionally as admin).
- **Backup schedule**: Wi-Fi only, and run only between chosen hours (Back up now ignores both).
- **Parental control** (local): PIN-locked Settings and a list of the only chats shown. **Emergency contact**: one-tap SOS message + location to a chosen chat. Both under Privacy & Security.
- **Accounts**: other accounts show their last-known unread count in the account list.
- **Notifications (Android)**: system notifications for new messages while the app is in the background; "Stay connected in the background" foreground service; see docs/NOTIFICATIONS.md.
- **Windows screen share** prefers H.264 (falls back to VP8).

### Phase 35z2 - Later list, part 1

- **Connected websites** (Settings > Devices): see websites signed in with Telegram, disconnect one or all.
- **Group/channel statistics** page for admins (members, views, shares, reactions with change %).
- **View-once / timed video** (the "disappearing" chat menu now accepts videos as well as photos).
- Already present before this round (checked in code, so not rebuilt): text-to-voice, QR link sharing, secret chats, opening bot web apps.
- Not built: story posting, emergency contact, parental control, universal inbox (see docs/NEXT_SESSION.md).

### Phase 35y - Business chat lists, hash obfuscation, private keyboard

- **Business**: greeting, away message and chatbot can be limited to chosen chats ("Selected chats" + chat picker chips).
- **Release builds**: the embedded API hash is XOR-obfuscated (`scripts/ci/obfuscate_hash.py`, `AppConfig.decodeHash`) so it is not a plain string in the binary. Obfuscation only; it can still be recovered.
- **Chat settings**: "Private keyboard" switch (keyboard is asked not to learn from chat typing).
- Vault lock mismatch message reworded ("Entries do not match").
- **Drive**: video uploads now carry a thumbnail frame (made with libmpv before upload), so cloud-only videos show a picture before they are downloaded.
- **Groups/channels**: "Join requests" page (admins with invite right): approve or decline waiting people.
- **Backup docs**: Android already keeps backup running through its foreground service; BACKUP.md corrected (WorkManager not needed / not built).
- Still open (see `docs/NEXT_SESSION.md`): Android WorkManager backup, H.264 screen share, call push, Drive cloud-video thumbnails, phone slide-in panel, the larger "later" list.

### Phase 35x - Windows native link fix

- `native/calls/CMakeLists.txt`: link vcpkg zlib by pattern (gzip.cpp: `deflate`/`inflate` unresolved); fail early with the library list if none is found.

### Phase 35w - test fixes

- Files page: the ☰ button is only shown on wide windows (phones keep the category chips), fixing the small-phone header overflow; the tests open the panel first.

### Phase 35v - Windows window, thumbnails, Vault lock, Drive menu, selection

- **Windows**: first-open window size now fits the screen (80 %, centred, minimum 360x520), so it no longer opens under the taskbar.
- **Gallery**: video thumbnails (one frame per video via libmpv, cached on disk, one at a time, player disposed each time); new "Backed up" filter next to "Not backed up".
- **Profile**: the Support button sits at the top-right like in Settings.
- **Vault**: items open and play (photos zoom, videos play) with thumbnails; tapping no longer unhides. Select mode (Select button, long-press) with Select all / Unselect all / Unhide. New Vault lock: PIN, pattern (3x3 pad) and fingerprint, stored as a salted hash.
- **Drive**: the category side panel is behind a ☰ button (tap to open, tap to close). Files have a visible Select button; with a selection, Select all and Unselect all buttons appear.
- **Groups/channels**: owner switch "Restrict saving content". Bypassing someone else's protection is still deliberately not built.
- **Native**: Windows wrapper forces `<mutex>` into tgcalls files that forget it.

### Phase 35u - native build fixes

- Android: symbol check captured `nm` output first (`nm | grep -q` under pipefail failed with SIGPIPE, falsely reporting `cc_max_layer` missing).
- Windows: `_USE_MATH_DEFINES` for the wrapper (tgcalls `FakeVideoTrackSource.cpp` uses `M_PI`).

### Phase 35t - native build fixes (rnnoise M_PI on Windows)

- `native/rnnoise/CMakeLists.txt`: define `_USE_MATH_DEFINES` for clang-cl/MSVC (tg_owt itself now builds on Windows).

### Phase 35s - native build fixes

- Android: tgcalls needs `rnnoise.h`; rnnoise (xiph, pinned `RNNOISE_TAG`) is now fetched and compiled into the library. Screen-share service Kotlin null-safety fixed.
- Windows: Visual Studio environment is loaded and `cl` is named explicitly (the runner's MinGW was picked up), pkgconf is passed to tg_owt, rnnoise is built with clang-cl.
- Tests: bore tunnel test, drive home tile overflow, fast scrollbar thumb.

### Phase 35n - CI fixes, Windows camera, giveaways, gift upgrade, Business chatbot/intro

- CI: fixed analyzer errors/warnings from the 35m log (type promotion, `_Bubble` link handling, `VideoCallSession`, imports, raw types, `RadioGroup`, brace lints).
- Windows camera sending (1:1 and group) through native Media Foundation capture in `cloudora_calls.dll` (`camera_win.h`).
- Windows screen share: pick the whole screen or one window.
- Boost page: start a prepaid giveaway. Stars page: upgrade a received gift. Business: intro and chatbot.
- Windows self-view for the native camera; system-audio share (WASAPI loopback through `FakeAudioDeviceModule`).
- Buy Stars and create giveaways through Telegram's payment page; gift transfer and resale; Business intro sticker; giveaway/gift messages shown in chats.
- Privacy: optional "Keep deleted messages" (in-session, marked).
- Not possible: watching RTMP streams and passkeys (no TDLib API). Not built on purpose: protected-content bypass, spoofed Premium.

### Phase 35l - group voice chats, Windows call engine, message links, feature-parity audit

- Group / voice chats (group and channel menu "Voice chat"): join a running voice chat or start one (admin), mute / unmute, speaker, participant list with speaking ring. Audio via tgcalls `GroupInstanceCustomImpl` (`native/calls/cloudora_group.cpp`, C API `cg_*`) and TDLib `joinVideoChat`. Written but not compiled or run.
- Windows native calls: `scripts/native/build_calls_windows.ps1`, CMake Windows branch, WASAPI audio, `with_calls` input on the Windows workflow, `cloudora_calls.dll` bundled when built. Windows can receive video but not send camera video.
- Message menu: copy link to message (TDLib `getMessageLink`).
- Group video (camera, receive), group screen sharing (Android MediaProjection service, Windows GDI grabber), RTMP live-stream key dialog (channel/group menu). Native additions in `native/calls/group_video.h`, `screen_win.h`, `cloudora_group.cpp`; Android `ScreenShareService.kt` + `cloudora/screen` channel.
- Quick replies (settings page, send from a chat, used by Business greeting/away), Saved Messages topics, boosts page (level, boost, link, boosters), Stars balance/history, gifts (send, received), Business (hours, location, greeting, away) - all over TDLib via `TelegramExtrasGateway`; Telegram's refusal (Premium/Business needed) is shown as is.
- New tests: group call controller (incl. video channels, screen, camera rejoin), TDLib group call gateway, TDLib extras gateway, extras pages.
- New `docs/TELEGRAM_FEATURE_PARITY.md`: honest per-feature status against official Telegram and the alternative clients. `docs/CALLS.md` rewritten.

### Phase 35j - share links, in-app Telegram links, app icons, fast scrollbar, video-call alternative

- Browser download links (LAN/hotspot/port-forward) for Drive files and chat media; app must stay open. Menu: file menus, preview bar, chat message menu; "Shared links" page from the profile card.
- t.me / tg:// links in chat open inside the app: open chat, or join / request to join.
- Multiple launcher icons (Android activity-aliases) + picker in Appearance.
- Google-Photos-style draggable scrollbar with date bubble in Gallery; scrubber in Drive grid and list.
- Video/group call alternative: private Jitsi room link sent to the chat.
- Share links reach the whole internet: pure-Dart `bore` tunnel (own relay optional), Cloudflare quick tunnel on Windows, or an own public address/port. One source per link, many parallel downloads and ranges, every file type (document, photo, video, audio, voice, animation) and split `.partNNN` uploads joined into one download.
- Native 1:1 video calls: tgcalls video in `native/calls` (camera frames pushed from Dart, remote frames converted to RGBA), `camera` plugin on Android, video call button and camera/flip controls. Not compiled or run here.
- Background backup: Android foreground service (`BackupService.kt`, data-sync) and Windows tray + start with Windows.
- Local chat folders (device only, unlimited, ids < 0) next to Telegram's folders.
- Message details (IDs, date, sender, file) in the message menu.

### Phase 35i - accounts, themes, Drive fixes, Vault, Telegram settings parity (both editions unless noted)
- **Accounts**: remove an account (long-press or the remove button); the same phone number cannot be added twice; every sign-in step has a back button that returns to the current account.
- **Downloads** survive closing the app (queue saved to `downloads_queue.json`, unfinished ones restart). Snackbars follow the theme.
- **Info panel** in the file preview opens under the info icon (top right); delete button in the preview.
- **Drive**: grid view has per-item menus (delete, share, rename...); swipe left/right in the viewer to change file; press-and-drag to select many files (Drive and Gallery, auto-scrolls at the edges); category cards show the full name; messaging-only switches removed from Drive's Privacy & Security.
- **Floating pill navigation bar** (Chats / Contacts / Settings / Profile, and Gallery / Drive / Profile).
- **Vault** (Profile): hide Drive files and Gallery photos separately; hidden items leave every list and show only in the Vault; the app passcode is asked when set.
- **Support** button inside Profile.
- **Theme presets**: Standard, Telegram, Anime, Aesthetic, Hacker, Glass.
- **Admin permission editing**: switches and custom title per administrator.
- **Telegram settings parity**: Chat Settings (text size, corners, list lines, swipe gesture, send with Enter, media and sound switches, units), Power Saving, Notifications page, Translate messages with language list, Privacy additions (voice messages, auto-delete default, account self-destruct, clear payment info, delete synced contacts, suggest frequent contacts, secret-chat options).
- Wired to behaviour: text size, corners, list lines, swipe gesture, send with Enter, smooth transitions. The other new switches are stored on the device only.
- Not built: anti-recall, protected-content bypass, spoofed Premium, video/group calls, passkeys, Windows background backup (see docs).


## 35z10
- Cloudora Drive front page redone like Google Photos: top bar (logo + "Backup is on/off", "+", profile picture with the account popup), floating bottom bar (Photos, Collections, Drive) with a round Search button, a floating date pill with a "Photos view" menu, and the thicker fast scrollbar.
- New pages: Backup status (switch, what is not backed up, gear for detailed settings), Photos view (layout / dates / backup marks), Collections (pinned shortcuts with Edit, folders of this device, smart collections), Search (tip, quick collections, search field at the bottom).
- The Profile tab is gone (profile, Photos view, Backup settings and Settings are in the account popup). The Telegram part (full edition) is unchanged.
- Test fixes: bot-button kind, story viewer timing, reply-keyboard widget leak, fullscreen test string, settings "Off" count.

## 35z5
- Mini apps: popups (`web_app_open_popup`), per-bot cloud storage (kept in the phone's secure storage), biometrics (fingerprint/face via the OS; token kept in secure storage), accelerometer / gyroscope / device orientation (Android; Windows answers UNSUPPORTED). New dependency: `sensors_plus`.
- Fixes from the analyze log: `WebsitesGateway` pattern in devices page; unused test import.
- Mini apps: location (per-bot consent), phone-number and write-access requests, file download (https, asks first, saved to Downloads), share-to-story (opens the story editor with the media, caption and link sticker), clipboard read, close confirmation, header/background colour.
- Stories: new full-screen viewer (progress bars, auto-advance, tap/hold/swipe, reactions, private replies, save, hide, and for your own stories: viewers list, delete, keep on profile).
- 35z6: mini apps now also do invoices (`web_app_open_invoice`, Stars pay; other providers open their page), "share message" (`web_app_send_prepared_message`), emoji status, fullscreen, orientation lock, settings button, home-screen query (answers unsupported), keyboard-button data (`web_app_data_send`).
- Bot reply keyboards (text, phone, location, mini-app keys; one-time keyboards hide) and `switch_inline` buttons (fill `@bot query` in the composer of the current chat).
- Story viewer: real progress for video stories.

## 0.9.0 (release candidate) - Phases 21 to 31 in one release

### Added - Aethryon Labs welcome, About, Support and Feedback
- First-launch **welcome dialog** (once; remembered in the settings file; older installs skip it).
- **About** shows the Aethryon Labs logo, company and developer credits (kept separate), the real
  app version (from package metadata), **Get In Touch** and **Support**.
- A small **Support** button in the top-right corner of Settings.
- Both links come from one place (`LinksService`), refreshed from AUS Central Links, cached, with
  built-in defaults. See docs/CENTRAL_LINKS.md.
- **Feedback** page in Settings (sends to AUS, no personal data).

### Added - chat media like Telegram
- **Play without downloading:** video, audio and voice start while they download (local streaming
  with seeking); a finished download plays from disk. No more "Downloading..." wait.
- **Download** button in the player and in the message menu, and a **Downloads** page (chat header)
  with progress, cancel, retry, open and "Save to Downloads".
- Tap a person's photo or name for the **contact page** (photo, status, phone, username, bio,
  message / call / mute, block / unblock). Groups open the group info as before.
- **Chat folder tabs:** the mouse wheel scrolls them sideways on a PC, left / right buttons appear
  when there is more to see; swipe on a phone.

### Fixed
- Chat bubble long-press menu, chat sheet overflow, dialogs that disposed their text controller
  while animating out, live-location stop, and several test expectations.
- CI: format check no longer fails on `pubspec.lock`; Android build frees runner disk space; the
  calls engine build now builds libjpeg for libyuv.

### Added - Phases 26 to 31 (chat extras, groups, bots, secret chats, screenshot block)
- **Translate** a message (Telegram's own translator; the app language is the target) and **Save to Saved Messages**.
- **Repeating scheduled message** (daily / weekly, 2-10 copies; Telegram has no repeat option, so each copy is its own scheduled message).
- **Polls and contact cards**: create and send; polls, locations, venues and contacts received are shown as readable text (no voting or map yet).
- **Notifications by chat type** (private chats, groups, channels) under Privacy and security.
- **Group and channel info**: member list with search, rename, description, slow mode, invite link, remove / ban a member, leave.
  Buttons appear only when Telegram says you have the right.
- **Bot command menu** in a chat with a bot.
- **Secret chats**: start from a contact (long-press); lock marker; forward, reactions, pin and scheduling are hidden there.
- **Screenshot block** (Android): hides Cloudora from screenshots, screen recording and the recent-apps preview.

### Added - deferred items and Phase 32 (second round, still in 0.9.0)
- **Report** a chat or a message: Cloudora walks through Telegram's own report steps (options, details text).
- **Wi-Fi only transfers** (Transfers sheet): queued transfers wait until Wi-Fi or cable; running ones are not interrupted.
- **Voice messages** (Android): record, stop and send, or discard. Needs the microphone permission.
- **Fingerprint / face unlock** (Android): the phone checks; opens the real app, never the decoy; the passcode still works.
- **Make admin / remove admin rights** in a group (when Telegram says you may promote).
- **Send a location** by typing coordinates (Cloudora never reads your GPS).
- **Read aloud** a message with the phone's own text-to-speech voice (English, Bangla if the phone has a voice).
- **Call records** (missed / declined / duration) appear as text in chats.
- New packages: `connectivity_plus`, `record`, `local_auth`, `flutter_tts`. Android overlay: microphone and biometric permissions, FragmentActivity, AppCompat launch theme.

### Added - third round (still in 0.9.0)
- **Chat export to PDF**: text is laid out with Flutter's own text engine (Bangla shaped correctly) and embedded as page images.
- **Edit chat folders**: create, rename, delete, choose chats; add / remove a chat from a folder in its action menu.
- **Admin: edit member permissions** (messages, media, polls, link previews, invite, pin, change info).
- **Low-data mode** (Telegram auto-download presets) and **clear imported contacts** (Privacy and security -> Data controls).
- **Stickers and saved GIFs** can be sent (static WebP stickers only; animated ones are not offered).
- **Location**: share where you are now (asks permission), **live location** (15 min / 1 h / 8 h, updates only while the app is open, stop button), or typed coordinates.
- **Disappearing photo** in normal private chats (not secret chats), 0 to 60 s timer.
- **Call in Telegram**: opens the person's profile in the official app (`tg://user?id=`).
- **Per-edition launcher icons** (Drive teal cloud, full blue cloud + chat bubble).
- New packages: `pdf`, `geolocator`, `url_launcher`. Android overlay adds location permissions.

### Added - Phase 32: voice calls (experimental, Android, full edition)
- 1:1 **voice calls**: call button in the chat menu, incoming-call screen (answer / decline), mute, speaker, emoji fingerprint, call timer, ongoing-call notification (foreground service).
- Telegram signalling through TDLib (`createCall`, `acceptCall`, `discardCall`, `sendCallSignalingData`, `updateCall`, `updateNewCallSignalingData`).
- Audio engine = Telegram's **tgcalls** (LGPL-3.0) + **tg_owt** (BSD-3-Clause), built from pinned sources by `scripts/native/build_calls_android.sh` into a **separate** `libcloudora_calls.so` (AAudio microphone/speaker). It is built only when CI is run with `with_calls` ticked; without it the app behaves as before ("Call in Telegram" stays).
- **Unverified**: nothing in this phase has been compiled or tried on a phone. The first CI run of the engine build is expected to need fixes.
- Calls ring only while the app is open and connected (no push service). Video, group calls and Windows are not included.

### Not built (and why)
- **Video and group calls**: not built (voice 1:1 only, see below).
- Background backup (WorkManager; a second TDLib client on the same database is unsafe), passkeys, topics, stories, mini apps (embedded web view).
- Needs the owner: Android signing keystore, libmpv / FFmpeg / PDFium licence check from the CI report, native Bangla review.

## Phases 24 and 25 (part of 0.9.0)

### Added - chat
- **Reactions** (quick row in the message menu, tap a chip to toggle), **forward** to another chat, **pin / unpin** a message.
- **Archive** (long-press a chat; archived chats page), **mark as unread / read**, **clear history** (for me, or for everyone in private chats).
- **Drafts**: the unsent text is kept by Telegram and shown as "Draft:" in the list; **auto-delete timer** (1 day / 1 week / 1 month).
- **Search filters** inside a chat: photos, videos, files, audio, links.
- **Export a chat** to text or HTML in the download folder (messages and file names; not the media).
- **Warnings** on shortened, IP-address, look-alike and hidden-host links, and on files that can run code. A warning only, never a guarantee.
- **Proxy** settings (SOCKS5, HTTP, MTProto) under Privacy and security.

### Added - Drive and app
- **ZIP**: extract a ZIP from Drive into a folder (zip-slip protected, about 200 MB / 1 GB unpacked limits) and pack local files into a ZIP to upload.
- **Accent colour** choice (Appearance). Version 0.9.0+9.

### Fixed
- Chat list no longer needs the app-wide scope object to render (safer in tests and previews).

### Not in this release
- File versions (Telegram cannot replace a sent file), QR share of Drive files (no public link), voice recording, report, contact sync control, translation, notification settings (Phase 26 / 27).

## Unreleased - Phases 21 to 23 (imports, integrity, notes, vault, app protection, URL upload, folder rules)

### Added
- **Import from other chats** (Drive -> More -> Import): pick a channel, group or Saved Messages;
  its documents appear read-only under `Imported/<chat name>` and are rescanned at every refresh.
  Removing a source forgets the local rows only. Files that were sent as photos, videos or audio
  (not as documents) are not imported.
- **Safer delete**: "Delete forever" now deletes Telegram messages only in the Cloudora storage chat.
  Imported files are only forgotten locally, never deleted on Telegram.
- **Integrity check** (Drive -> More): lists files that are missing on Telegram or have size 0 and can
  forget the missing ones (local rows only).
- **Notes on files**: a private note per file (selection menu), kept on this device only.
- **Encrypted vault** (Drive -> More -> Add to encrypted vault; selection menu -> Decrypt a copy):
  files are encrypted on the device with AES-256-GCM (password-derived key, PBKDF2-HMAC-SHA256,
  1 MiB chunks, tamper and truncation detection) and uploaded as `name.cvault`. The decrypted copy
  is saved in the download folder. File names are not hidden; a forgotten password cannot be recovered.
- **Lock now**, **decoy passcode** and **hidden chats** (Settings -> Privacy -> Passcode, chat long-press
  -> Hide chat, eye button above the chat list). A decoy passcode opens the app with hidden chats
  concealed and no way to reveal them.
- **Upload from a link** (Drive -> More): public http/https links, up to 2 GB, downloaded to the
  device and then uploaded.
- **Transfers**: pause / resume the queue (running transfers continue) and a parallel limit of 1 to 4
  that is remembered.
- **Folder rules** (Drive -> More): move top-level files by extension, category or name into folders when you
  press Apply. Only the local index changes.

### Not in this release
- Biometric unlock, hiding the app in the app switcher and blocking screenshots (native Android changes).
- Wi-Fi-only transfers, background backup, Gallery video thumbnails, low-data mode.
- Hidden chats are hidden from the chat list only; search, forwarding targets and notifications are not filtered.
- Several upload channels, index export/import between accounts (not needed: the index is rebuilt from Telegram).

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

## Phase 34j
- Shared media page (photos, videos, files, audio, links) opened from the contact page.
- Image cache capped at 64 MiB / 300 images; chat bubbles wrapped in RepaintBoundary.
- Photo/video gallery: opens at once, previous/next preview strip, arrow keys, swipe, in-place video streaming, download button.
- Fix: all accounts share one TDLib receive loop and messages go to their own client (the "closed" event of the account being left could end the new account's session).
- Login: "No code? Sign in with a QR code" on the code screen, with a note when the code goes to the Telegram app.
- Fix: calls build (AAudio name clash, API-28 setters looked up at run time).
- Fix: group/channel info no longer fails when the member list is hidden (channels) or full info is refused.
- Chat three-dot menu is now a popup anchored at the button (was a bottom sheet).
- Group/channel info: large avatar and Shared media entry.

## Phase 35
- Message formatting: bold/italic/underline/strike/mono/spoiler and tappable links render; composer has a formatting menu (`**b** __i__ ^^u^^ ~~s~~ ||spoiler|| `mono``); Windows Enter sends, Shift+Enter new line.
- Chat header status line (online / last seen / N members) and live "typing…" / recording indicators; own typing is sent.
- Profile: add / edit / delete contact, share contact, mute durations, clear history, delete chat, Shared media (contact and group), add members.
- Chat list: delete chat; New menu (group, channel, join by invite link).
- Messages: select several (copy, forward, delete), delete for me / for everyone, edited mark, forwarded-from label, link preview card, jump-to-latest button.

## Phase 35b — fork-client features (unverified: not built or run in the sandbox)
- Privacy: ghost mode (no read receipts, no typing indicator), send links without preview, streamer mode (masks phone numbers).
- Chats: forward without author, swipe-to-reply (mobile), pinned message bar, @mention suggestions in groups, unread-first sorting, "mark all as read", chat background colours.
- Lints: single quotes in SQLite repositories, language page no longer uses deprecated RadioListTile.
- Deliberately NOT built: message-deletion retention (anti-recall), bypassing protected content, local Premium.

## Phase 35c — remaining fork-client features (unverified: not built or run in the sandbox)
- Appearance: bubble-free messages, font family (default / serif / monospace), Persian (Solar Hijri) calendar for chat dates, text replacer (rules applied to outgoing text).
- Forum topics: topic list from the group menu; a topic opens as its own chat view (history by thread, sends reply into the topic).
- Stories: bar above the chat list, viewer through the media gallery; ghost mode does not mark stories as seen.
- Mini apps: bots with a menu-button web app get an "Open mini app" item (opens in the system browser, no embedded web view).
- Voice transcription through Telegram's own speech recognition (needs Telegram Premium; no on-device Whisper).
- Sticker sets: back up names to the clipboard and restore them later.
- Proxies: add from a `tg://proxy`, `tg://socks`, `t.me/proxy` or `t.me/socks` link.
- Already present: phone-number privacy (Privacy settings → Phone number).
- Not possible with TDLib: custom MTProto server addresses, VMess/Shadowsocks proxies (need their own proxy core).
- Premium-like limits raised on the client: up to 10 accounts (was 5); chats can be pinned beyond Telegram's own pin limit (extra pins are kept on this device).

## Phase 35e (unverified: not built or run in the sandbox)
- Drive: files above 1.9 GB are uploaded as numbered parts (`name.part001`, …) because Telegram refuses single uploads above 2 GB; `joinParts` joins them (no UI for joining yet).
- 16 accent colours (was 7), auto-translate of incoming messages (Appearance → Auto-translate messages).

## Phase 35f (unverified: not built or run in the sandbox)
- Drive: "Join file parts" in the more-menu joins downloaded `.part001…` files back into the original.
- Chat: combine selected messages into the input field, double-tap to reply, swipe-left (inverted) reply, undo/redo in the input, chat statistics (from loaded messages).
- Proxy: optional automatic switch to the next saved proxy when connecting takes more than 25 seconds.
- Already present: original filenames are kept for downloads.
- Not possible / not built: OpenKeychain (PGP), custom emoji packs (sending needs Telegram Premium), showing the data centre for users without a photo (TDLib does not expose it).

## Phase 35g
- Fixed CI analyze error in chats_tab (mark-all-read used a missing field) and the unused-element warning in chat_labels; braces added to long one-line ifs; ignore comments for known false positives (cancel_subscriptions, close_sinks).

## Phase 35h
- Tests fixed after CI run (850 passed, 4 failed): contact add test clears the pre-filled last name; record comparison with a list; typing indicator test pumps twice; New-chat menu items no longer overflow (Flexible + ellipsis).
