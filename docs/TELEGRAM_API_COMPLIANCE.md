# Telegram API compliance review

Reviewed against the published *Telegram API Terms of Service* (https://core.telegram.org/api/terms)
on 31 October 2026. Terms can change; re-check before every release. This is an engineering review,
not legal advice.

| Term | Requirement (short) | Status |
|---|---|---|
| 1.1 | Guard user privacy, follow Security Guidelines | See `SECURITY.md`, `PRIVACY.md`. No telemetry; session key in OS secure store. |
| 1.3 | Basic Telegram features work; do not force others to install your app | Files are ordinary documents in the user's own channel; viewable in any Telegram client. Cloudora-specific data is only the optional caption `cloudora:v1 {"p":"/folder"}`. |
| 1.4 | No acting without the user's knowledge and consent; no interference with basic features | Channel creation, upload, download and message deletion happen only on explicit user actions; delete needs a confirmation. No ghost mode, no read-receipt or typing changes. |
| 1.5 | No use of Telegram data to train AI/ML | Not done. |
| 2.1 | Own `api_id` | **You must register your own at my.telegram.org and supply it via the `TELEGRAM_API_ID`/`TELEGRAM_API_HASH` secrets.** The repository contains none. |
| 2.2 | Say prominently that the app uses the Telegram API (store description and in-app intro) | In-app: welcome screen and Settings -> About. **Action for you:** put the same sentence at the top of any store/GitHub Release description (the release notes template includes it). |
| 2.3 | App title must not contain "Telegram" unless preceded by "Unofficial" | The name is "Cloudora". Keep "Telegram" out of the title/package id. |
| 2.4 | No official Telegram logo | The icon is original artwork; no Telegram marks are used. |
| 3.x | Monetisation disclosure; support sponsored messages for channel content | Free, no ads. Cloudora reads only the user's own private storage channel and does not display channel feeds. If that changes, re-review 3.3. |
| 4.x | Violations: 10 days to fix before API access may be cut | Keep a working contact (GitHub issues). |

Open risks: (a) a public build with embedded `api_hash` can be extracted and reused by others; Telegram
ties abuse to the `api_id`, so a leak could affect your app's API access. Prefer a private repository
or accept this consciously (`release.yml` asks for explicit confirmation). (b) Heavy automated use can
trigger FLOOD_WAIT; the transfer manager backs off but cannot prevent it.
