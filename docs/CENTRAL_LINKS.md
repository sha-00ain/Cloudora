# Central links, About, Support and Feedback

Cloudora is part of the Aethryon Labs ecosystem. Two links (Get In Touch and Support) are
managed centrally by AUS (Aethryon Universal Update System) so they can change without an app
release. The server side (`GET /v1/links`, `POST /v1/feedback`) is **not** part of this repository.

## Where things are
| What | Code |
| --- | --- |
| Link model, validation, cache and refresh rules | `lib/domain/links/remote_links.dart` |
| HTTP fetch and file cache | `lib/data/io/links_io.dart` |
| The one place the UI reads the URLs from | `AppScope.links` (`LinksService.current`); `openAppLink()` in `lib/features/branding/branding.dart` |
| Welcome dialog (first launch) | `lib/features/onboarding/welcome_gate.dart` |
| About (credits, version, Get In Touch, Support) | `lib/features/settings/about_page.dart` |
| Separate Support button | top-right corner of the Settings page header (`SupportButton`) |
| Feedback page and sender | `lib/features/feedback/`, `lib/data/io/feedback_io.dart` |
| Logo | `assets/branding/aethryon_labs.png` |

## Rules implemented (from the AUS "Central Links" document)
1. Compiled-in default URLs are the last resort.
2. Refresh at start and then every 6 hours, in the background, with `If-None-Match`.
3. Only `schema_version` 1, integer `config_version` >= 1 and not lower than the stored one, and two
   valid https URLs (no credentials, no localhost or private addresses) are accepted.
4. The validated document and ETag are cached in `links.json` (app support folder).
5. Network error, non-200, bad JSON, > 8 KiB or invalid content: the previous copy stays.
6. The URL is read at the moment of the tap. Nothing is opened automatically.
7. The request carries no identifier of the user.

The AUS address is `AppConfig.ausBaseUrl` (override: `--dart-define=CLOUDORA_AUS_URL=...`).
It is a public address, not a secret.

## Status (honest)
The Dart client is written and unit-tested against fakes. It has **not** been run against the real
AUS server from this repository's CI, so end-to-end remote updates are untested. Android
`WorkManager` scheduling is not used: refresh happens while the app runs (start + every 6 hours).

## Feedback
`POST <AUS>/v1/feedback` with `source` (app id), `message` (3-2000 characters), `category`, optional
`contact`, `appVersion`, `platform` and an empty honeypot `website`. 202 shows a thank-you and clears
the box; any failure keeps the text; 429 asks to wait. No device id, IP or account data is sent.
The Feedback entry is in Settings (not in the welcome dialog).
