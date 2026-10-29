# Telegram integration

## Library and versions

TDLib **1.8.69**, commit `0e88653dcbf4e44c73cb655a05b58cd749a91169`, built
from source in CI (`scripts/native/`). Dart side: `lib/integrations/telegram/`
(`dart:ffi` + `package:ffi`). No third-party TDLib Dart package is used.

Native requirements: Android arm64 `libtdjson.so` (static OpenSSL 3.5.9,
static libc++); Windows x64 `tdjson.dll` + vcpkg OpenSSL/zlib DLLs + VC++
runtime. Both are built, symbol-checked and (Windows) load-tested in CI.

## API credentials (do this yourself)

1. Sign in at <https://my.telegram.org> → *API development tools*.
2. Create an application. Note **api_id** and **api_hash**.
   Telegram's terms require each app to use its own api_id. Do not use the
   sample id from other projects; it is rate-limited and will fail for users.
3. Pass them at build time, never in source:
   `--dart-define=CLOUDORA_API_ID=… --dart-define=CLOUDORA_API_HASH=…`
   or as GitHub secrets `TELEGRAM_API_ID` / `TELEGRAM_API_HASH` and run the
   Android/Windows workflow manually with `embed_credentials` enabled.

Four different things, never to be confused:

| Item | Where it lives | Secret? |
|---|---|---|
| api_id / api_hash | compiled into the client | Identifies the *app*. Anything in a distributed binary can be extracted, so a GitHub Secret does **not** protect it once shipped. Keep it out of public repos and public artifacts; treat extraction as possible. |
| Login code | typed by the user, sent straight to Telegram | Yes. Never stored or logged. |
| Two-step password | typed by the user, sent straight to Telegram | Yes. Held only in the text field, cleared after a failure. |
| Session (auth keys) | inside TDLib's encrypted database | Yes. Key in OS secure storage. |

## Sign-in flow

Welcome (independent-client disclosure) → phone (country code + number,
validated locally to E.164) → code (shows how it was delivered; resend only
when Telegram offers `next_type`, with its timeout) → password if required →
home. Requests used: `setTdlibParameters`, `setAuthenticationPhoneNumber`,
`checkAuthenticationCode`, `resendAuthenticationCode`,
`checkAuthenticationPassword`, `getMe`, `logOut`, `close`.

Handled: invalid phone, invalid/expired code, wrong password, flood wait (with
seconds), no network, timeout, revoked session, missing credentials, native
library failure, unsupported steps (e-mail, sign-up, other-device, premium).
Not handled yet: new-account sign-up, e-mail verification, QR login.

## Logout semantics

- **Sign out** sends `logOut`: Telegram ends *this device's* session, then
  local data is deleted. Remote messages/files are not touched.
- If Telegram is unreachable, local data is still deleted and the user is
  told the session may remain listed under *Settings → Devices* until removed
  there. Cloudora does not claim a remote revocation it could not confirm.
- "Use a different number" closes the client, wipes local data (no session
  existed) and starts clean.

## Compliance notes (Telegram API terms, as read during Phase 0)

- Own api_id: required (above). Users must be told the app uses the Telegram
  API: done on the welcome and settings screens.
- App title must not contain "Telegram"; official logo not used: satisfied
  (the Cloudora mark is a cloud icon).
- If an app exposes **channel** content it must support official sponsored
  messages: not applicable in Phase 1 (no channel content is shown); must be
  re-checked before any Phase 2+ feature reads channels.
- Telegram states accounts using unofficial clients are monitored and abuse is
  banned. Use a test account during development.
- Telegram's separate content-licensing/AI-scraping terms apply to API use.

## Limits (not yet verified)

File-size and storage limits, rate limits for transfers and "unlimited
storage" claims are **not** asserted anywhere. They will be verified from
official sources in Phase 3.
