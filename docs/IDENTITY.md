# Application identity

| Item | Value | Notes |
|---|---|---|
| Name | Cloudora Drive (file storage) and Cloudora (Drive + chat, later) | Must not contain "Telegram" (API Terms 2.3) |
| Android application id | Drive `com.cloudora.drive`, Cloudora `com.cloudora.app` | **Permanent once published**: changing it later breaks updates. Set in `scripts/ci/generate_platforms.sh` (`APPLICATION_ID`) *before* the first public release if you own a different domain. The code package (namespace) stays `com.cloudora.app` for both. |
| Windows executable | `cloudora.exe` for every edition; window title and product name per edition | The product name decides the data folder, so editions never share a sign-in |
| Icon | original artwork in `assets/icon/drive/` and `assets/icon/full/` (one icon per edition) | Regenerate with `python3 scripts/design/make_icons.py` |
| Licence | Apache-2.0 (`LICENSE`, `NOTICE`) | |
| Disclosure | "Independent app, uses the Telegram API, not endorsed by Telegram" | In-app (welcome, About) and in release notes |
