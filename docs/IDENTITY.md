# Application identity

| Item | Value | Notes |
|---|---|---|
| Name | Cloudora | Must not contain "Telegram" (API Terms 2.3) |
| Android application id | `com.cloudora.app` | **Permanent once published**: changing it later breaks updates. Change it in `scripts/ci/generate_platforms.sh` (`APP_ID`) *before* the first public release if you own a different domain. |
| Windows executable | `cloudora.exe`, window title "Cloudora" | |
| Icon | original artwork in `assets/icon/` | Regenerate with `python3 scripts/design/make_icons.py` |
| Licence | see `LICENSE` | |
| Disclosure | "Independent app, uses the Telegram API, not endorsed by Telegram" | In-app (welcome, About) and in release notes |
