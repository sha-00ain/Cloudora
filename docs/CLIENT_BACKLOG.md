> Note: checkboxes below are stale; CHANGELOG.md is the source of truth for what is done.

# Cloudora lite clients: full backlog (Windows Rust + Android Kotlin)

Goal: stay small, fast and low-RAM while covering what Telegram's official apps and the popular
forks/alternative clients (Telegram X, Plus, Nekogram, Forkgram, Kotatogram, 64Gram, AyuGram,
Unigram, Nicegram, Graph, FOSS) offer. Legend: [x] done, [ ] planned, [~] partly, [no] will not be built.

## Done so far (35z11 - 35z15)
Login (phone, code, 2FA, QR on Windows), chats, themes (7), Bangla, photos/files, search,
reply/edit/delete/forward/reactions, pin/mute/archive, contacts, older history, drafts,
polls, photo viewer, stickers (static), Android voice, privacy, sessions, blocked, storage,
read-receipt option, connection banner, Android background service, installer, signing.

## Batch 1 - chat quality of life
- [ ] Chat folders (tabs) with include/exclude rules
- [ ] Saved Messages shortcut
- [ ] Send without sound (silent)
- [ ] Forward without author name (send as copy)
- [ ] Copy message text / copy link (Android; Windows via PowerShell clip)
- [ ] Open links (tap/click), @mentions, #hashtags
- [ ] Jump to replied message, pinned-message banner
- [ ] Mark all chats as read
- [ ] Font size and compact chat list (appearance options, like Nekogram/Plus)
- [ ] Message selection mode: multi-delete, multi-forward

## Batch 2 - composer and content
- [ ] Rich text entities shown (bold, italic, code, links, spoilers) and sending markdown
- [ ] Link previews
- [ ] Scheduled messages, reminders ("Remind me")
- [ ] Voice recording on Windows (WASAPI via own FFI), video notes view
- [ ] GIF / video inline playback (small decoder or platform player), animated stickers (Lottie renderer)
- [ ] Emoji picker, sticker/GIF picker, recent stickers, custom emoji display
- [ ] Albums (multi-photo send and view), captions, send as file
- [ ] Locations, contacts, venues view; share location
- [ ] Translate message (Telegram's own translate API) and per-chat auto-translate

## Batch 3 - groups, channels, people
- [ ] Group/channel info: members list, admins, invite links, join/leave, create group/channel
- [ ] Admin tools: ban/restrict, delete-all-from-user, slow mode, topics (forum) view
- [ ] Comments in channels (discussion threads), polls creation, quizzes
- [ ] Stories: view, post, privacy
- [ ] Profile: edit name/bio/username/photo, phone-number privacy, birthday
- [ ] Contacts: add/delete/import, nearby (no), search public chats
- [ ] Mentions/unread-reaction navigation, per-chat notification exceptions, custom sounds

## Batch 4 - account and security
- [ ] Multi-account (several TDLib data dirs), quick switcher
- [ ] 2FA set/change, recovery email, auto-delete messages, self-destruct, passcode lock + biometrics
- [ ] Secret chats (TDLib supports them)
- [ ] Data/storage: per-chat storage, auto-download rules, proxy (MTProto/SOCKS5), data-saver mode
- [ ] Export chat history to HTML/JSON, local backup of settings
- [ ] Login on new device by QR scanning from Android, log-out confirmation, session tools

## Batch 5 - fork-style extras (only what is legitimate)
- [x] Read receipts off (read quietly, mark manually)
- [ ] Ghost-style options that only avoid sending optional signals: no "typing", no online status updates
- [ ] Keep deleted messages locally for the current session (opt-in; never presented as server data)
- [ ] Message edit history kept for the session, "deleted" marker
- [ ] Hide/replace UI parts: hide stories bar, hide archived, hide phone number, compact mode
- [ ] Per-chat appearance: bubble radius, font, accent colour overrides, own theme editor and import/export
- [ ] Chat/user ID and raw message info view (developer tools), message-link copy
- [ ] Quick reply templates, text snippets, auto-reply (own account only), message filters (mute words)
- [ ] Translation of UI via custom language packs (Telegram language packs API)

## Batch 6 - platform and polish
- [ ] Windows: tray icon, start-in-tray, autostart, toast actions (reply from toast), taskbar badge, drag and drop files, paste image from clipboard, global hotkey
- [ ] Android: share sheet receive (share text/images into a chat), shortcuts, bubbles/direct reply notifications, widgets, per-chat notification channels, dark/light follow system
- [ ] Accessibility: screen-reader labels, keyboard navigation, scalable fonts, RTL
- [ ] Update checker (GitHub releases), crash log export, in-app "send diagnostics"
- [ ] Performance budget tests in CI (startup time, idle RAM, APK/exe size gates)

## Calls and Drive (separate tracks)
- [ ] Voice and video calls: needs the native tgcalls/WebRTC engine linked into Rust (FFI) and Kotlin (JNI); large size cost, kept optional
- [ ] Group voice chats / live streams (watching others' streams: not planned)
- [ ] Drive/backup edition: paused until you re-enable it

## Will not be built
- Bypassing protected-content / forwarding restrictions or screenshot blocks
- Spoofed local Premium, fake badges, fake read/online data
- Watching streams or reading content the account has no access to
- Anything that hides the app's identity from Telegram or evades bans/limits
- Passkeys (not supported by TDLib clients)
- Closed-app push without a relay service (Telegram sends FCM only to official apps; the Android foreground service is the supported alternative)

## Size and memory rules for every batch
Core stays std-only; no new heavy crates; images are decoded on demand and cached small;
only the open chat's messages are kept; every batch must keep the exe near its current size.
