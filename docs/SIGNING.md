# Secure signing

## Android
A release APK must be signed with **your own upload key**. Anyone with the key can publish updates
that Android accepts as yours, and **a lost key cannot be recovered**, so back it up offline.

1. Create the key once, on your own machine (needs a JDK):
   ```
   keytool -genkeypair -v -keystore cloudora-release.jks -alias cloudora -keyalg RSA -keysize 4096 -validity 10000
   ```
   Choose strong passwords. Never commit the file; `.gitignore` and `check_release.sh` block it.
2. Add four **repository secrets** (Settings -> Secrets and variables -> Actions):
   - `ANDROID_KEYSTORE_BASE64`: `base64 -w0 cloudora-release.jks` (Git Bash) printed and pasted
   - `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` (`cloudora`), `ANDROID_KEY_PASSWORD`
3. Run the **Release** workflow. It zip-aligns and signs with `apksigner`, verifies the signature and
   prints the signer certificate fingerprint. Without these secrets the APK stays **debug-signed** and
   is labelled `-DEBUG-SIGNED` and marked pre-release.
4. Keep the keystore backup and passwords in a password manager. Do not paste them in chats or issues.

Updating an installed app requires the same signing key; switching from the debug-signed CI APK to a
release-signed APK needs an uninstall first.

## Windows
The ZIP is **not Authenticode-signed** (a certificate costs money and is not available here).
Windows SmartScreen will warn on first run ("More info" -> "Run anyway"). Publish the SHA-256 from
`SHA256SUMS` so users can verify the download. Signing options later: a code-signing certificate or
Azure Trusted Signing, added as a step after packaging.

## GitHub
Actions are pinned to commit SHAs. The release job is the only one with `contents: write`, and it
only creates a **draft** release. Review the draft, then publish by hand.
