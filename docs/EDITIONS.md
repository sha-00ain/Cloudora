# Editions

Cloudora is built in two editions from one code base, so people install only what they need
(many prefer the official Telegram app for chatting).

| Edition | Contents | Android id | Windows data folder | Status |
|---|---|---|---|---|
| **Cloudora Drive** | File storage on your own Telegram account | `com.cloudora.drive` | `Cloudora Drive` | Built by CI |
| **Cloudora** | Drive + a Telegram chat section | `com.cloudora.app` | `Cloudora` | Built by CI (run the Android / Windows workflow with `edition: full`) |

* Chosen at build time: `CLOUDORA_EDITION=drive|full` for `scripts/ci/generate_platforms.sh`
  and `--dart-define=CLOUDORA_EDITION=...` for Flutter. The default is `drive`.
* `AppEdition.hasChat` is a compile-time constant. Chat code will sit behind it so the Drive build
  stays small; it is not a runtime switch.
* The two editions have different application ids and data folders, so they can be installed side
  by side. Each has its own sign-in and file index.
* Moving from the earlier 0.7.x test builds: the Android app now installs as a **new app**
  (`com.cloudora.drive`) and the Windows data folder changes, so you sign in once more. Your files
  are untouched in the Telegram channel ("Find an existing channel" adopts it). The old app and the
  old Windows folder (`%APPDATA%\com.cloudora\cloudora`) can be removed by hand.
