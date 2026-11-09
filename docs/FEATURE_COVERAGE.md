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
| Messaging | forward, reactions, pin message, drafts, auto-delete timer | Phase 24 |
| Messaging | secret chats | Later (needs TDLib secret-chat flow and its own UI) |
| Messaging | read receipts, typing, last seen | Done as Telegram's own privacy settings; hiding them as an app feature: Not allowed |
| Media | photo, video, audio, document, large files, multiple upload, streaming, download manager, shared-media gallery | Done |
| Media | voice message playback | Done; recording voice / video messages: Phase 24 |
| Media | GIF, stickers, emoji | stickers shown as emoji text; sending stickers / GIF search: Later |
| Calls | voice, video, group calls, screen share, voice chat, live streaming | Later (needs Telegram's call library as a native build; very large) |
| Groups | public / private / supergroup, join, member list | basic chats Done; admin system, permissions, topics, join requests, invite links, polls, statistics, slow mode, group bots: Later |
| Channels | reading, posting where allowed | Done; channel admin tools, comments, statistics: Later |
| Stories | viewing, posting | Later |
| Privacy | 2FA, passcode, block, privacy controls, sessions, hide phone number | Done |
| Privacy | report users | Phase 24 |
| Bots | bot API, inline bots, mini apps, payments | Later (mini apps need an embedded web view) |
| Profile | profile, username, photo, bio, user status | Done |
| Profile | contact synchronization | Phase 24 |
| Other | multi-account, dark mode, languages, themes | Done; custom theme colours: Phase 25 |
| Other | notification management | Phase 24 (settings only; no push without a background service) |
| Other | proxy support | Phase 24 (TDLib proxy settings) |
| Other | translation, polls and quizzes (viewing), location sharing (viewing) | Phase 24 (translation needs Telegram Premium for some chats; verified first) |
| Other | Premium | not applicable |
| Other | web app | not planned (separate project) |

## B. New ideas (list 2)

| Idea | State |
|---|---|
| Schedule recurring messages | Phase 24 (done locally with a repeat rule that schedules the next one) |
| Message version history, undo edit | Phase 24 (local history of own edits) |
| Priority messages, bookmarking with categories, private notes in chats | Phase 24 (stored in Saved Messages / locally) |
| Temporary chat mode | Phase 24 (Telegram's auto-delete timer) |
| Advanced search with filters, chat export to HTML / PDF, chat backup and restore | Phase 24 |
| Message recall notification | Not allowed (deleted-message retention, API Terms) |
| AI smart replies, summaries, assistant, sentiment, AI search, AI voice assistant, content / image generation, AI moderation, AI scam detection, AI notifications, AI chat organization, AI meeting assistant | Needs an outside service |
| Real-time translation, voice-to-text | Phase 24 using Telegram's own features where available; otherwise Needs an outside service |
| Text-to-voice | Later (platform speech engine) |
| End-to-end encrypted cloud chats | Not possible (Telegram protocol) |
| Screenshot / screen-recording protection of the app | Phase 22 (Android secure flag; Windows has no equivalent) |
| Screenshot detection of others, intruder selfie, anonymous chat mode | Not allowed / not possible (camera spying on the user is out; Telegram has no anonymous mode) |
| Disappearing media, one-time view | Later (TDLib self-destruct content; viewing only, nothing is kept) |
| Hidden / locked conversations, fake password mode, panic button | Phase 22 |
| Encrypted local database | Done (TDLib database key in secure storage) |
| Device-based access control, trusted-device login approval, login alerts | Done through Telegram's sessions; own approval flow: Needs a server |
| Private keyboard mode | Later (incognito keyboard flag on Android) |
| Built-in cloud drive, folders, preview without download, resume interrupted downloads, duplicate detection, usage analytics, automatic backup | Done |
| File version control | Phase 25 |
| Password-protected sharing, expiring links, download links, share-link analytics | Needs a server |
| File checksum verification, file access history | Phase 21 |
| Cloud file compression | Phase 25 |
| Cross-chat file sharing | Done (share to chats) |
| Remote file access | Done (the same account on another device) |
| Collaborative file editing | Needs a server |
| Group, call, channel, social, creator, business, developer features (sections D to J) | Needs a server, or Later; none are planned in the lightweight client |
| Multiple account switching | Done |
| Universal inbox | Done for one account; all accounts at once: Later |
| Smart chat categorization, advanced notification rules, per-chat notification profiles | Phase 24 |
| Offline messaging queue | Telegram's library queues messages itself; no extra work |
| Low data mode, battery optimization mode | Phase 23 |
| Accessibility | Phase 25 review (labels, text scaling, contrast) |
| Clipboard sync, universal device sync | Needs a server (Telegram Saved Messages can carry text) |
| Scam link detection, suspicious file detection | Phase 24 (local rules, clearly labelled as a warning, not a guarantee) |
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
| Voice message privacy, link preview privacy, read time privacy, contact sync control, delete synced contacts, delete cloud drafts, frequent-contact suggestions | Phase 24 (only the ones Telegram's API exposes; checked against the pinned TDLib first) |
| Secret chats, E2E, self-destruct, screenshot notifications in secret chats | Later |
| Auto-delete messages, disappearing media, one-time view | Phase 24 (auto-delete), Later (others) |
| Forwarding restrictions, protected content | Respected when shown; bypassing: Not allowed |
| Delete chat history, delete for both sides | Delete own message for everyone: Done; clear history: Phase 24 |
| App passcode, auto-lock timer | Done |
| Fingerprint / Face lock, biometrics | Phase 22 |
| Hide content in app switcher | Phase 22 (Android) |
| Passcode recovery protection | Done (lock-out, no recovery that bypasses it) |
| Group and channel security, story privacy | Later |
| Call privacy (who can call, p2p, block unknown callers) | Done as privacy settings; the calls themselves: Later |
| Clear local cache | Done |
| Manage connected websites, login email | Later |
| Report spam, fake accounts, impersonation, scams | Phase 24 |
| Account restrictions, spam appeal | Telegram's own bot (@SpamBot) |
| Phone number change, account deactivation, trusted devices, login history | via Telegram app; sessions list Done |

## D. Google Drive and new Drive ideas (list 4)

| Item | State |
|---|---|
| Upload, download, folders, rename, move and copy, delete, trash and restore, previews (image, video, audio, PDF, documents), search, filters, starred, recent, tags, bulk operations, offline access, storage analytics, usage | Done |
| Sharing | share to Telegram chats Done; public / private links, permissions, shared with me, shared drives: Needs a server |
| Version history | Phase 25 |
| Comments, activity history | Phase 21 (local notes and access history); shared comments: Needs a server |
| Automatic backup and sync | Done (while the app is open); background on Android: Phase 23 |
| Notifications | Phase 24 settings |
| AI features (assistant, PDF summary, document chat, smart search, auto-categorization, OCR, translation) | Needs an outside service; simple local type categories exist |
| Duplicate finder, bulk rename, bulk operations | Done |
| Smart folder automation, scheduled automation | Phase 23 |
| Upload / download queue, pause and resume, automatic retry | queue, retry, cancel Done; pause and resume: Phase 23 |
| Large file upload | Done (Telegram's own limits apply) |
| Remote URL upload | Phase 23 |
| Telegram channel import, group import, saved messages import, automatic channel monitoring | Phase 21 |
| Multi-bot storage, bot switching, smart distribution, bot health | Phase 21 (multiple storage channels first), then Later for bots |
| File integrity checker, recovery system | Phase 21 |
| Password-protected sharing, expiring and one-time links, download limits, link analytics, custom URL | Needs a server |
| QR code sharing | Phase 25 (QR of a Telegram message link; works for members of the chat only) |
| Private vault, client-side encryption | Phase 22 |
| Two-factor authentication, device and session management | Done |
| Photo gallery, video streaming, music player | Done |
| ZIP extractor | Phase 25; RAR: Not planned (the RAR format is proprietary; reading needs a licence) |
| Compression | Phase 25 (ZIP) |
| Cloud-to-cloud migration | Phase 21 (index export and import between accounts) |
| API access, webhooks, team workspace, admin dashboard | Needs a server |
| Bandwidth management | Phase 23 |

## Plan

* **Phase 21 - Drive storage core**: several storage channels, import from a channel, group or
  Saved Messages, channel watching, integrity checker, checksum verification, recovery, access
  history, notes on files, index export and import.
* **Phase 22 - Vault and app protection**: private vault with client-side encryption, biometric
  unlock, panic lock, decoy passcode, hidden chats, hide content in the app switcher and block
  screenshots (Android).
* **Phase 23 - Transfers and automation**: remote URL upload, pause and resume, bandwidth rules
  (Wi-Fi only, parallel limit), folder rules, scheduled and background backup on Android, Gallery
  video thumbnails, low-data and battery modes.
* **Phase 24 - Chat completion**: forward, reactions, pin message, drafts, auto-delete timer,
  archive, mark unread, voice recording, notification rules, proxy, report, contact sync controls,
  clear history, delete account, translation where Telegram offers it, search filters, export and
  backup of chats, recurring scheduled messages, bookmarks with categories, private notes, link
  warnings.
* **Phase 25 - Files and release**: file versions, ZIP extract and compress, QR sharing, theme
  colours, accessibility review, Android signing in CI, licence review (libmpv, FFmpeg, PDFium),
  Bangla review, version bump, separate launcher icons.

Anything marked "Needs a server" or "Needs an outside service" stays out until you decide to run a
server or accept an outside service; it will not be added quietly.
