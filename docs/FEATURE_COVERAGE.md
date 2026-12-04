# Feature coverage

Every item from the three idea lists (Telegram features and new ideas, Telegram privacy and
security, Google Drive and new Drive ideas) with one of these states:

* **Done** - in the app now (not yet verified on a device unless the checklist says so).
* **Phase N** - scheduled; see the plan at the end.
* **Later** - possible with Telegram's own client API but large; no phase yet.
* **Needs a server** - cannot work in an app that has no server of its own.
* **Needs an outside service** - would send user data to a third party; only with an explicit
  opt-in and the user's own key, never by default.
* **Not allowed** - against the Telegram API Terms or the platform rules.

## A. Telegram - existing features (list 1)

| Area | Items | State |
|---|---|---|
| Messaging | one-to-one, group, private chats, cloud messages, edit, delete, reply, search, Saved Messages, scheduled messages | Done |
| Messaging | chat folders | Done (read-only); editing folders: Later |
| Messaging | forward, reactions, pin message, drafts, auto-delete timer | Done (Phase 24): forward, quick reactions, pin / unpin, drafts (kept by Telegram), auto-delete timer |
| Messaging | secret chats | Later (needs TDLib secret-chat flow and its own UI) |
| Messaging | read receipts, typing, last seen | Done as Telegram's own privacy settings; hiding them as an app feature: Not allowed |
| Media | photo, video, audio, document, large files, multiple upload, streaming, download manager, shared-media gallery | Done |
| Media | voice message playback | Done; recording voice / video messages: Phase 33 (deferred, needs a native plugin) |
| Media | GIF, stickers, emoji | stickers shown as emoji text; sending stickers / GIF search: Later |
| Calls | voice, video, group calls, screen share, voice chat, live streaming | Later (needs Telegram's call library as a native build; very large) |
| Groups | public / private / supergroup, join, member list | basic chats Done; admin system, permissions, topics, join requests, invite links, polls, statistics, slow mode, group bots: Later |
| Channels | reading, posting where allowed | Done; channel admin tools, comments, statistics: Later |
| Stories | viewing, posting | Later |
| Privacy | 2FA, passcode, block, privacy controls, sessions, hide phone number | Done |
| Privacy | report users | Phase 26 (the TDLib report call changed between versions; verify against the pinned TDLib first) |
| Bots | bot API, inline bots, mini apps, payments | Later (mini apps need an embedded web view) |
| Profile | profile, username, photo, bio, user status | Done |
| Profile | contact synchronization | Phase 26 |
| Other | multi-account, dark mode, languages, themes | Done; accent colour choice Done (Phase 25) |
| Other | notification management | Phase 26 (settings only; no push without a background service, see Phase 27) |
| Other | proxy support | Done (Phase 24): SOCKS5, HTTP, MTProto; no proxy is provided or recommended |
| Other | translation, polls and quizzes (viewing), location sharing (viewing) | Phase 26 (translation needs Telegram Premium for some chats; verified first) |
| Other | Premium | not applicable |
| Other | web app | not planned (separate project) |

## B. New ideas (list 2)

| Idea | State |
|---|---|
| Schedule recurring messages | Phase 26 |
| Message version history, undo edit | Phase 26 (local history of own edits) |
| Priority messages, bookmarking with categories, private notes in chats | Phase 26 |
| Temporary chat mode | Done (Phase 24): Telegram's auto-delete timer |
| Advanced search with filters, chat export to HTML / PDF, chat backup and restore | Done (Phase 24): search filters (photos, videos, files, audio, links) and export to text / HTML. PDF export, backup and restore: Phase 26 |
| Message recall notification | Not allowed (deleted-message retention, API Terms) |
| AI smart replies, summaries, assistant, sentiment, AI search, AI voice assistant, content / image generation, AI moderation, AI scam detection, AI notifications, AI chat organization, AI meeting assistant | Needs an outside service |
| Real-time translation, voice-to-text | Phase 26 using Telegram's own features where available; otherwise Needs an outside service |
| Text-to-voice | Later (platform speech engine) |
| End-to-end encrypted cloud chats | Not possible (Telegram protocol) |
| Screenshot / screen-recording protection of the app | Phase 27 (Android secure flag needs a native change in the generated Android project; Windows has no equivalent) |
| Screenshot detection of others, intruder selfie, anonymous chat mode | Not allowed / not possible (camera spying on the user is out; Telegram has no anonymous mode) |
| Disappearing media, one-time view | Later (TDLib self-destruct content; viewing only, nothing is kept) |
| Hidden / locked conversations, fake password mode, panic button | Done (Phase 22): hide a chat behind the passcode, decoy passcode, Lock now. Hidden only from the chat list, see SECURITY.md |
| Encrypted local database | Done (TDLib database key in secure storage) |
| Device-based access control, trusted-device login approval, login alerts | Done through Telegram's sessions; own approval flow: Needs a server |
| Private keyboard mode | Later (incognito keyboard flag on Android) |
| Built-in cloud drive, folders, preview without download, resume interrupted downloads, duplicate detection, usage analytics, automatic backup | Done |
| File version control | Not possible: Telegram cannot replace the content of a sent file; a second upload is a separate file (the duplicate finder helps to tidy up) |
| Password-protected sharing, expiring links, download links, share-link analytics | Needs a server |
| File checksum verification | Later (Telegram gives no file hash without downloading; the integrity check compares sizes and presence) |
| File access history | Done ("Recent" view) |
| Cloud file compression | Done (Phase 25): pack local files into a ZIP and upload; ZIP up to about 200 MB |
| Cross-chat file sharing | Done (share to chats) |
| Remote file access | Done (the same account on another device) |
| Collaborative file editing | Needs a server |
| Group, call, channel, social, creator, business, developer features (sections D to J) | Needs a server, or Later; none are planned in the lightweight client |
| Multiple account switching | Done |
| Universal inbox | Done for one account; all accounts at once: Later |
| Smart chat categorization, advanced notification rules, per-chat notification profiles | Phase 26 |
| Offline messaging queue | Telegram's library queues messages itself; no extra work |
| Low data mode, battery optimization mode | Later (parallel-transfer limit 1 to 4 is Done) |
| Accessibility | Partly done: text size, high contrast, true black, tooltips on buttons. A screen-reader review on a real device: Phase 27 |
| Clipboard sync, universal device sync | Needs a server (Telegram Saved Messages can carry text) |
| Scam link detection, suspicious file detection | Done (Phase 24): local rules show a warning for shortened, IP, look-alike and hidden-host links and for program files; a warning, not a guarantee |
| Parental control, digital wellbeing, screen time | Later |
| Emergency contact | Later |

## C. Telegram privacy and security (list 3)

| Group | State |
|---|---|
| 2FA, login password, recovery email state, sessions, terminate others, device info and location in sessions | Done |
| New-login notifications | Telegram sends them in the chat from Telegram; shown like any message |
| Passkeys | Later (platform API) |
| Account self-destruction timer | Done (set); delete account now: Phase 24 |
| Phone number, find by number, last seen, photo, bio, birthday, forwards, calls, peer-to-peer, group invites | Done |
| Voice message privacy, link preview privacy, read time privacy, contact sync control, delete synced contacts, delete cloud drafts, frequent-contact suggestions | Phase 26 (only the ones Telegram's API exposes; checked against the pinned TDLib) |
| Secret chats, E2E, self-destruct, screenshot notifications in secret chats | Later |
| Auto-delete messages, disappearing media, one-time view | Done (auto-delete, Phase 24); disappearing media, one-time view: Phase 29 |
| Forwarding restrictions, protected content | Respected when shown; bypassing: Not allowed |
| Delete chat history, delete for both sides | Delete own message for everyone: Done; clear history: Phase 24 |
| App passcode, auto-lock timer | Done |
| Fingerprint / Face lock, biometrics | Phase 27 (needs the local_auth plugin, a licence check and a native change) |
| Hide content in app switcher | Phase 27 (Android secure flag, native change) |
| Passcode recovery protection | Done (lock-out, no recovery that bypasses it) |
| Group and channel security, story privacy | Later |
| Call privacy (who can call, p2p, block unknown callers) | Done as privacy settings; the calls themselves: Later |
| Clear local cache | Done |
| Manage connected websites, login email | Later |
| Report spam, fake accounts, impersonation, scams | Phase 26 |
| Account restrictions, spam appeal | Telegram's own bot (@SpamBot) |
| Phone number change, account deactivation, trusted devices, login history | via Telegram app; sessions list Done |

## D. Google Drive and new Drive ideas (list 4)

| Item | State |
|---|---|
| Upload, download, folders, rename, move and copy, delete, trash and restore, previews (image, video, audio, PDF, documents), search, filters, starred, recent, tags, bulk operations, offline access, storage analytics, usage | Done |
| Sharing | share to Telegram chats Done; public / private links, permissions, shared with me, shared drives: Needs a server |
| Version history | Not possible, see File version control |
| Comments, activity history | Done: private notes on files (this device only) and the Recent view; shared comments: Needs a server |
| Automatic backup and sync | Done (while the app is open); background on Android: Phase 23 |
| Notifications | Phase 26 settings |
| AI features (assistant, PDF summary, document chat, smart search, auto-categorization, OCR, translation) | Needs an outside service; simple local type categories exist |
| Duplicate finder, bulk rename, bulk operations | Done |
| Smart folder automation | Done (Phase 23): folder rules by extension, category or name, applied on request. Scheduled automation: Later |
| Upload / download queue, pause and resume, automatic retry | queue, retry, cancel Done; pause of the queue (running transfers continue) Done; resuming a half-sent upload after a restart: Telegram's library decides |
| Large file upload | Done (Telegram's own limits apply) |
| Remote URL upload | Done (Phase 23): public http/https links, up to 2 GB, downloaded to the device first |
| Telegram channel import, group import, saved messages import, automatic channel monitoring | Done (Phase 21): read-only import of documents from other chats into Imported/<chat>, rescanned at every refresh. Photos, videos and audio sent as media are not imported |
| Multi-bot storage, bot switching, smart distribution, bot health | Multiple upload channels: not done on purpose (the index assumes one; import sources cover reading other chats). Bots: Later |
| File integrity checker, recovery system | Done (Phase 21): finds files missing on Telegram or with size 0; the index is rebuilt from the channel |
| Password-protected sharing, expiring and one-time links, download limits, link analytics, custom URL | Needs a server |
| QR code sharing | Not built: Drive has no public link; a private channel link opens only for members. Later if a public channel link is wanted |
| Private vault, client-side encryption | Done (Phase 22): AES-256-GCM, file names stay visible |
| Two-factor authentication, device and session management | Done |
| Photo gallery, video streaming, music player | Done |
| ZIP extractor | Done (Phase 25): ZIP only, with zip-slip protection and size limits; RAR: Not planned (proprietary) |
| Compression | Done (Phase 25, ZIP) |
| Cloud-to-cloud migration | Not applicable: the index is rebuilt from the Telegram channel, so there is nothing to export |
| API access, webhooks, team workspace, admin dashboard | Needs a server |
| Bandwidth management | Parallel limit and queue pause Done; Wi-Fi only: Phase 27 (needs a connectivity plugin) |

## Plan

* **Phase 21 - Drive storage core (done)**: read-only import from other chats, integrity check,
  notes on files, guarded purge.
* **Phase 22 - Vault and app protection (done, with exceptions)**: encrypted vault, Lock now,
  decoy passcode, hidden chats. Moved to Phase 27 because they need native project changes:
  biometric unlock, hide content in the app switcher, block screenshots.
* **Phase 23 - Transfers and automation (done, with exceptions)**: remote URL upload, queue pause,
  parallel limit, folder rules. Moved to Phase 27: Wi-Fi only (connectivity plugin),
  background backup on Android (WorkManager), Gallery video thumbnails (plugin), low-data and
  battery modes.
* **Phase 24 - Chat completion (done, with exceptions)**: forward, reactions, pin message, archive, mark unread,
  clear history, drafts, auto-delete timer, search filters, chat export, link and file warnings, proxy.
  Moved to Phase 26: report, contact sync control, notification settings, translation, recurring messages,
  edit history, PDF export / backup. Voice recording moved to Phase 27 (needs a recording plugin).
* **Phase 25 - Files and release (done, with exceptions)**: ZIP extract / compress, accent colour, version 0.9.0.
  Not possible: file versions, QR share of Drive files. Moved to Phase 27: native items, launcher icons per edition.
  Needs a person: licence review (libmpv / FFmpeg / PDFium), native Bangla review, Android signing secrets.

## Phases 26 to 31 - done in code (untested on a device)
* **Phase 26**: translation, Save to Saved Messages, repeating scheduled messages, polls / locations / contacts shown as text,
  notification defaults per chat type. **Not built**: report (Telegram's flow differs per TDLib version), contact sync control,
  edit history, PDF export (needs Bangla fonts), chat categories editing, restoring a backup into Telegram (not possible).
* **Phase 27**: Android screenshot block / recent-apps hiding. **Not built** (native plugins, no device to test): biometric unlock,
  Wi-Fi-only transfers, voice recording, WorkManager background backup, per-edition launcher icons, passkeys, low-data mode,
  screen-reader review.
* **Phase 28**: member list, info editing, slow mode, invite link, remove / ban, leave. **Not built**: promote admin,
  permissions, topics, join by link, channel posting tools.
* **Phase 29**: create polls, contact cards. **Not built**: stickers, GIF search, location sharing, disappearing / one-time media,
  text-to-voice.
* **Phase 30**: bot command menu. **Not built**: stories, inline bots, mini apps (need an embedded web view per platform).
* **Phase 31**: secret chats (start from contact, lock marker, safe feature set). Secret chats exist only on this device.

## Second round (deferred items and Phase 32) - done in code, untested on a device
Report (Telegram's own steps), Wi-Fi only transfers, voice message recording (Android), fingerprint / face unlock (Android),
make / remove admin, send location by coordinates, read aloud (system voice), call records shown in chats.
**Phase 32 (calls) is not built**: see `docs/CALLS.md`.

## Phases still to do
* **Calls**: waits for your decision on `docs/CALLS.md` (options listed there).
* **Still not built**: contact sync control, PDF export, folder editing, background backup (WorkManager), per-edition launcher icons,
  passkeys, low-data mode, admin permission editing, topics, stickers / GIF sending, live location, stories, mini apps,
  disappearing / one-time media. Each one is either a large native piece or needs an API shape that cannot be checked without a device.
* **Stay out unless you decide otherwise**: everything that needs a server (expiring or password links, webhooks,
  team workspace, admin dashboard, collaborative editing, clipboard sync) or an outside AI service.

**Third round (Phase 33, blind, unrun):** PDF export, folder editing, member permission editing, low-data mode, clear imported contacts,
sticker / GIF sending, share location + live location (foreground), disappearing photos (non-secret private chats),
"Call in Telegram" (opens official app), per-edition launcher icons.
**Phase 32 (voice calls, Android, experimental, unverified):** signalling, call screen, AAudio engine glue, CI engine build (`with_calls`).
**Still not built:** video / group calls, Windows calls, call push (ringing while the app is closed), background backup (WorkManager), passkeys, topics, stories, mini apps.
**Owner tasks:** Android signing keystore, libmpv / FFmpeg / PDFium licence review, native Bangla review.
