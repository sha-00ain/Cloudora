# Troubleshooting

| Symptom | What to do |
|---|---|
| "Telegram credentials are missing" | The build has no api_id/api_hash. Rebuild via the CI workflow with `embed_credentials` ticked and the `TELEGRAM_API_ID`/`TELEGRAM_API_HASH` secrets set. |
| Windows: app does not start / DLL error | Extract the whole ZIP first (do not run from inside it). Report the message; CI verifies `tdjson.dll` loads. |
| Windows: SmartScreen warning | Expected for an unsigned app. More info -> Run anyway. |
| Android: "App not installed" | An app with the same id but a different signature is installed. Uninstall it first (this removes local data; Telegram files are untouched). |
| Login code never arrives | Check the Telegram app on another device (codes come as a Telegram message first); use Resend after the cooldown. |
| "Too many attempts" / flood wait | Wait the stated time; Cloudora cannot shorten it. |
| Uploads stay in progress | Check the connection banner; large files take time. Cancel and Retry from Transfers. |
| "Missing on Telegram" files | The message was deleted in Telegram. Use "Remove from index" to clear the entry. |
| File list empty after reinstall | Files tab -> "Find existing channel" and adopt your old "Cloudora" channel. |
| "Saved file list was reset" | The local database was damaged or belonged to another account; it is rebuilt from Telegram. Stars and tags are lost. A `.corrupt-*` copy stays beside it. |
| Cache is large | Menu -> Storage and cache -> Clear cache. |
| Sign-in loops after Telegram ended the session | Sign in again; use the same account to keep your data. |
Reporting: open an issue at https://github.com/sha-00ain/Cloudora/issues with the app version,
platform and what you did. Never include login codes, passwords, api_hash or session files.
