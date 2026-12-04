# Roadmap

Done: Drive (folders, previews, streaming, sharing, backup), chat client, own identity, QR login, privacy page, multiple accounts, Gallery, Telegram-style Profile and Settings, two-step verification, devices, blocked users, app passcode, chat folders (read-only), duplicate finder, bulk rename, storage analytics, transfer queue controls, music player, chat mute / pin, scheduled messages, read-only import from other chats, integrity check, file notes, encrypted vault, Lock now, decoy passcode, hidden chats, URL upload, queue pause, parallel limit, folder rules, forward / reactions / pin / archive / drafts / auto-delete / export, link warnings, proxy, ZIP extract / compress, accent colour.

## Next: calls (decision needed, see CALLS.md) and the remaining deferred items
Phases 26-31 are coded (untested on a device). See "Phases still to do" at the end of FEATURE_COVERAGE.md (chat extras and account privacy, native protection and platform, groups and channels, media and rich content, stories / bots / mini apps, secret chats, calls). Several upload channels are not planned: the index
assumes one; other chats are read through import sources.
* Real background backup on Android (WorkManager); video thumbnails in the Gallery; sharing from
  the Gallery viewer.
* Notifications page (needs push / a background service), editing chat folders in the app,
  biometric unlock for the passcode and Android secure flag (native changes; Phase 27).

## Ideas, to be added step by step (from your list), only where Telegram's API Terms allow
Drive: file versions, password-protected and expiring share links, ZIP extractor,
QR sharing, private vault (client-side
encryption).
Chat: saved-message categories, translation, voice-to-text,
OCR, per-chat notification profiles, low-data mode.
Not planned (Telegram API Terms): ghost mode, hidden online/typing status, keeping
self-destructing messages.
