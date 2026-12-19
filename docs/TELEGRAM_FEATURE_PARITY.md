# Telegram feature parity - honest status (Phase 35l, 2026-12-19)

**Read this first.** This audit was written in a sandbox that has **no Flutter, Dart, Android NDK, MSVC or device**.
Nothing listed here has been compiled, analysed, unit-tested or run by the author of this change. "IMPLEMENTED" means
"the code exists and is wired to a real TDLib call or a real local behaviour", not "verified on a phone". The CI run
(`flutter analyze`, `flutter test`, builds) and the manual checklist (`docs/MANUAL_TEST_CHECKLIST.md`) are the verification.

Status words: **IMPLEMENTED** (new in this or a recent phase), **ALREADY IMPLEMENTED** (existed before; not redone),
**PARTIALLY IMPLEMENTED**, **BLOCKED** (cannot be done with the available API/platform), **NOT APPLICABLE**, and
**DELIBERATELY NOT BUILT** (possible, but against Telegram's API terms or other people's privacy).

Editions: *Drive* = Cloudora Drive only; *Full* = Drive + Chat (`--dart-define=CLOUDORA_EDITION=full`). Chat features are Full only.
Platforms: Android arm64 + Windows x64 unless stated. Source client = where the idea is known from (no code was copied from GPL clients).

## 1. Calls
| Feature | Status | Source | Files | Platform | Remaining / blocker |
|---|---|---|---|---|---|
| 1:1 voice calls (tgcalls) | PARTIALLY IMPLEMENTED | Telegram | `native/calls/`, `lib/data/io/call_engine.dart`, `lib/features/calls/` | Android, Windows | Written, never built or run. Needs CI `with_calls`, then a two-device test. |
| 1:1 video calls | PARTIALLY IMPLEMENTED | Telegram | `cloudora_calls.cpp`, `camera_feeder.dart` | Android send+receive; Windows receive only | Windows camera sending: `camera_windows` has no image stream. Unverified. |
| Group / voice chats (audio) | IMPLEMENTED (unverified) | Telegram | `cloudora_group.cpp`, `group_call_engine.dart`, `tdlib_group_call_gateway.dart`, `group_call_controller.dart`, `group_call_screen.dart` | Android, Windows | Never built. Joins muted; unmute needs the right Telegram permission. |
| Group video (camera + receive) | IMPLEMENTED (unverified) | Telegram | `cloudora_group.cpp`, `group_video.h`, `group_call_controller.dart` | Android send+receive; Windows receive | Adding the camera after joining re-joins (audio gap). VP8 only. |
| Group screen sharing | IMPLEMENTED (unverified) | Telegram | `screen_win.h`, `ScreenShareService.kt`, `screen_capture.dart` | Android (MediaProjection), Windows (GDI main monitor) | No system-audio sharing, no window picker. |
| RTMP live stream: broadcast key/URL | IMPLEMENTED | Telegram | `rtmp_dialog.dart` (`getVideoChatRtmpUrl`) | both | You push from OBS; the app itself does not encode a stream. |
| RTMP live stream: watching one | NOT IMPLEMENTED | Telegram | - | - | Needs tgcalls stream-segment playback (`getVideoChatStreamSegment`). |
| Call fallback (Jitsi link, "Call in Telegram") | ALREADY IMPLEMENTED | - | `conversation_view.dart` | both | - |

## 2. Messaging and chat
| Feature | Status | Source | Notes |
|---|---|---|---|
| Edit, delete, reply, forward, pin, drafts, reactions, search, scheduled messages, saved messages | ALREADY IMPLEMENTED | Telegram | `lib/features/chat/` |
| Polls (create/vote), stickers/GIF picker, translation, topics (forums), stories bar, secret chats | ALREADY IMPLEMENTED | Telegram | `chat_extras.dart`, `sticker_picker.dart`, `topics_page.dart`, `stories_bar.dart`; secret-chat depth: see manual checklist |
| Message details (ids, date, sender, file) | IMPLEMENTED | Nekogram / Forkgram | `conversation_view.dart` `msg-details` |
| Copy link to message | IMPLEMENTED | Telegram / forks | TDLib `getMessageLink`; no link for private/secret chats (shown honestly) |
| In-app t.me / tg:// links (open, join, request to join) | ALREADY IMPLEMENTED | Telegram | `telegram_link_flow.dart` |
| Local (device-only) chat folders, unlimited | IMPLEMENTED | Forkgram / Nekogram idea | `chat_list_controller.dart`, `manage_folders_page.dart` |
| Telegram chat folders | ALREADY IMPLEMENTED | Telegram | server limits apply |
| Ghost mode (don't send read receipts / typing) | ALREADY IMPLEMENTED | AyuGram | `privacy_security_page.dart` |
| Text replacer, quick text tools | ALREADY IMPLEMENTED | forks | `text_replacer_page.dart` |
| Quick replies (create, edit, delete, send from chat) | IMPLEMENTED | Telegram | `quick_replies_page.dart`, `tdlib_extras_gateway.dart`. Telegram needs Premium/Business; its error is shown. |
| Saved Messages topics (by source, pin, delete) | IMPLEMENTED | Telegram | `saved_topics_page.dart` |
| Boosts (level, boost, link, boosters) | IMPLEMENTED | Telegram | `boost_page.dart`; boosting needs Premium; giveaways/gift codes not built |
| Stars balance + history, gifts (send with your Stars, received list) | IMPLEMENTED | Telegram | `stars_page.dart`. Buying Stars = store billing: BLOCKED. Gift upgrades/transfers/resale not built. |
| Business: hours, location (address only), greeting, away message, chat links (read) | IMPLEMENTED | Telegram | `business_page.dart`; needs Business subscription. Chatbots, intro, per-chat recipient lists not built. |
| People nearby | NOT APPLICABLE | Telegram | removed server-side in many regions |
| Passkeys | BLOCKED | Telegram | TDLib 1.8.69 `td_api` has no passkey methods (only the MTProto schema). |
| Keep messages others deleted (anti-recall) | DELIBERATELY NOT BUILT | AyuGram | Retains content a sender chose to remove; against Telegram API terms and the sender's privacy. |
| Save protected / self-destructing media, bypass forwarding restriction | DELIBERATELY NOT BUILT | forks | Circumvents the sender's setting. |
| Local "Premium" unlock, fake badges, emoji status, custom-emoji sending | BLOCKED / DELIBERATELY NOT BUILT | forks | Entitlements are enforced by Telegram's servers; faking them locally would only show false UI. |
| Raising the 2 GB upload limit | BLOCKED (server) | - | Alternative implemented: split into `.partNNN` and rejoin (also in share links). |
| Server-side counts (folders, pinned chats, channels) | BLOCKED (server) | - | Local folders are the alternative. |
| Custom MTProto server / DC picker, VMess/Shadowsocks proxies | BLOCKED | forks | TDLib speaks SOCKS5 / HTTP / MTProto proxies only. Those three are ALREADY IMPLEMENTED (`proxy_page.dart`). |

## 3. Drive, files, sharing (Cloudora's own)
| Feature | Status | Files |
|---|---|---|
| Browser download links (LAN, bore tunnel, Cloudflare on Windows, own address), per-link isolation, range requests, split files | IMPLEMENTED (unverified on a network) | `link_share_server.dart`, `public_tunnel.dart`, `tdlib_share_source.dart`. Public bore links are plain HTTP. App must stay open. |
| Google-Photos-style fast scrollbar | IMPLEMENTED | `fast_scrollbar.dart` |
| Background backup: Android foreground service; Windows tray + start with Windows | IMPLEMENTED (unverified) | `BackupService.kt`, `desktop_background.dart` |
| Multiple launcher icons, themes, accent colours | ALREADY IMPLEMENTED | Appearance page |

## 4. Security and privacy
App lock / passcode / decoy passcode, hidden chats, vault, sessions, blocked users, 2-step verification, secure flag: ALREADY IMPLEMENTED.
Signing the Android release with your own key store is a user task (`docs/SIGNING.md`).

## 5. Not applicable
Telegram Premium and Stars purchase flows (store-billed), web app.

## 6. What to do next
1. Push, let CI run, paste the log (analyze/format/test failures are expected somewhere in the ~60 files changed over phases 35j-35l).
2. Run CI once with `with_calls`; send the native build log. Then test a call between two devices.
3. Remaining NOT IMPLEMENTED: watching RTMP streams, giveaways, gift upgrades, Business chatbots/intro, window-picker and system-audio screen share.
