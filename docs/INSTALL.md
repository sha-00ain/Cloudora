# Installing Cloudora

You need a Telegram account. Cloudora cannot sign you in without the Telegram API credentials built
into your copy (see "No credentials" below).

## Android (arm64 phones, Android 7+ recommended)
1. Download `Cloudora-<version>-android-arm64.apk` from the GitHub Release (or CI artifact).
2. Verify (optional): compare `sha256sum` with `SHA256SUMS`.
3. Open the APK on the phone; allow "Install unknown apps" for your browser/file manager when asked.
4. Open Cloudora, enter your phone number, then the code Telegram sends you (and your two-step
   password if you set one).
5. Files tab -> "Create private channel" (once).
Updating: install the new APK over the old one (only works if both are signed with the same key).

## Windows 10/11 (64-bit)
1. Download `Cloudora-<version>-windows-x64.zip`; verify the SHA-256 if you like.
2. Right-click -> Extract All to a normal folder (not inside the ZIP).
3. Run `cloudora.exe`. SmartScreen may warn because the app is not signed: More info -> Run anyway.
4. Sign in as above. Downloads go to `Downloads\Cloudora`.
Uninstall: delete the folder; app data is in `%APPDATA%` under the Cloudora folder.

## No credentials
If the app shows "Telegram credentials are missing", this build was made without them. Use a release
built with `embed_credentials`, or build your own after registering an api_id at my.telegram.org
(see `docs/RELEASE.md`).
