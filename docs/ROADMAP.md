# Roadmap

Done: Drive (folders, previews, streaming, sharing, backup), chat client, own identity, QR login, privacy page, multiple accounts, Gallery, Telegram-style Profile and Settings, two-step verification, devices, blocked users, app passcode, chat folders (read-only), duplicate finder, bulk rename, storage analytics, transfer queue controls, music player, chat mute / pin, scheduled messages.

## Next phase: storage channels
* **Several storage channels** (Drive, optional): add an existing channel; auto backup always writes
  to the channel chosen for backup. The index currently assumes one channel (listing, "missing
  file" detection, trash), so this needs changes in those places and tests for each.
* Real background backup on Android (WorkManager); video thumbnails in the Gallery; sharing from
  the Gallery viewer.
* Notifications page (needs push / a background service), editing chat folders in the app,
  biometric unlock for the passcode (needs a new plugin and licence check).

## Ideas, to be added step by step (from your list), only where Telegram's API Terms allow
Drive: file versions, password-protected and expiring share links, ZIP extractor,
QR sharing, private vault (client-side
encryption).
Chat: saved-message categories, translation, voice-to-text,
OCR, per-chat notification profiles, low-data mode.
Not planned (Telegram API Terms): ghost mode, hidden online/typing status, keeping
self-destructing messages.
