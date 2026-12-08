# Cloudora Privacy Policy

Version for app 0.9.0 · 22 November 2026 · *Draft: have it reviewed by a lawyer before a public release.*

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

## Added in 0.9.0
- **Vault**: files you add to the vault are encrypted on your device before upload. The password is never stored or sent anywhere. File names stay visible to Telegram.
- **Hidden chats, decoy passcode**: the list of hidden chat ids and the passcode hashes are kept in the device's secure storage and never leave the device.
- **Notes on files, folder rules, import sources**: kept in the local index on your device only.
- **Upload from a link**: the app contacts the web address you type, directly from your device, to download the file. Nothing else is sent.
- **Proxy**: if you add a proxy, Telegram's traffic goes through that server and its owner can see that you connect to Telegram. Cloudora provides no proxy.
- **Link warnings** are checked on your device with simple rules; nothing is sent to any service.

## Added in Phases 26-31
- **Translate** sends the text of the message you choose to Telegram's translation service (through your account). Nothing else leaves the app.
- **Screenshot block** is a local Android window flag; nothing is sent anywhere.
- **Voice messages** are recorded to a temporary file, sent to Telegram and deleted. **Fingerprint unlock** is done by Android; Cloudora never sees biometric data. **Read aloud** uses the phone's own voice engine. **Wi-Fi only** reads the network type locally.
- **Reports** go to Telegram only.
- **Polls, contact cards, group tools, secret chats** go to Telegram like any other message. A contact card contains only what you type.

- Location is read only when you choose "Here" or "Live location"; live updates run only while the app is open. Nothing is sent otherwise.

- Voice calls (when the engine is built in): the microphone is used only during a call; the call key stays in memory; audio goes through Telegram's servers or peer-to-peer as chosen by Telegram (the "Allow P2P" setting of the call). An ongoing-call notification is shown while a call is active.


## Links and feedback (AUS)
The app asks the Aethryon Universal Update System for the two published links (Get In Touch,
Support) at start and every 6 hours. The request has no identifier. Feedback is sent only when you
press Send and contains your text, the optional contact you typed, the app version and the platform
name. See docs/CENTRAL_LINKS.md.
