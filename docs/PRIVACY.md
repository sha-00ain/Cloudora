# Cloudora Privacy Policy

Version for app 0.8.0 · 31 October 2026 · *Draft: have it reviewed by a lawyer before a public release.*

Cloudora is an independent app. It is **not** made, endorsed or operated by Telegram.

## What Cloudora does
Cloudora lets you use **your own Telegram account** as a personal cloud drive. Files you upload are
sent to a private channel that Cloudora creates in your account, after you tap to create it.

## Who sees your data
- **Telegram** processes everything you upload, the channel, and your account, under Telegram's own
  terms and privacy policy. Ordinary Telegram cloud chats are not end-to-end encrypted.
- **Cloudora's developer does not receive your data.** The app has no servers, no analytics, no
  crash reporting, no advertising and no tracking. Its only network peer is Telegram.

## What is stored on your device
| Data | Where | Notes |
|---|---|---|
| Telegram session and cache | app-support folder (`tdlib`) | Encrypted by TDLib; the key is in the OS secure store (Android Keystore / Windows DPAPI) |
| File list, folders, tags, stars, transfer history | app-support folder (`index`) | Plain SQLite. Contains file names and sizes, not file contents |
| Theme and language | `settings.json` | No account data |
| Downloaded files | Downloads folder you can see | Yours |
| Shared-file copies (Android) | app cache | Removed after about 3 days |
Not stored: login codes, your two-step password, or your phone number (beyond what TDLib itself keeps).

## Credentials
Cloudora needs a Telegram `api_id` / `api_hash` to talk to Telegram. They identify the app, not you.

## Your controls
- **Sign out** deletes the session key, the Telegram data and the file list from the device. It never
  deletes anything in Telegram.
- **Move to trash** is local only. **Delete forever** removes the message from your Telegram channel
  after you confirm.
- **Clear cache** frees Telegram's cached copies.
- Uninstalling removes all app data on the device. Files in your Telegram channel remain until you
  delete them in Telegram.

## Children
Cloudora is not directed at children; Telegram's own age rules apply.

## Changes and contact
Changes are listed in `CHANGELOG.md`. Questions: open an issue at
https://github.com/sha-00ain/Cloudora/issues (never post codes, passwords, api_hash or session files).
