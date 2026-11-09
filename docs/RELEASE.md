# CI/CD, artifacts and Git workflow

## Workflows (`.github/workflows/`)

| Name | Trigger | Does | Artifacts |
|---|---|---|---|
| **CI** | push to `main`, PRs, manual | pub get, `gen-l10n`, format check, `flutter analyze --no-fatal-infos`, tests, secret scan, licence report, script lint | `pubspec-lock`, `test-report`, `license-report`, `format-patch` (only on format failure) |
| **Android** | called by CI **only after** `validate` and `workflow-lint` pass; also manual (+ `embed_credentials`) | builds TDLib (cached), generates `android/`, builds arm64 release APK, verifies lib/app id/permission | `cloudora-drive-android-apk` and `cloudora-full-android-apk` |
| **Windows** | called by CI **only after** `validate` and `workflow-lint` pass; also manual (+ `embed_credentials`) | builds TDLib (cached), generates `windows/`, builds release, loads `tdjson.dll`, bundles VC++ runtime, zips, verifies | `cloudora-drive-windows-x64` and `cloudora-full-windows-x64` (each contains `cloudora-windows-x64.zip`) |

The first Android/Windows run compiles TDLib (and OpenSSL) from source and can
take 30-60+ minutes; later runs reuse the cache while `native/pins.env` and the
build script are unchanged. Actions are pinned to commit SHAs.

| **Auto-format** | **automatic** on every push to `main` that changes `lib/` or `test/` Dart files (and manual: formats the whole project) | formats only the Dart files the push changed and commits `style: dart format` to the branch; afterwards `git pull` and run **CI** manually (token pushes do not trigger workflows) | – |

`flutter analyze --no-fatal-infos`: errors and warnings fail the build;
informational lints do not. Formatting is enforced; if it fails, download the
`format-patch` artifact and run `git apply format.patch`.

## Windows DLL dependency rules

`scripts/native/WindowsDependencies.ps1` classifies every DLL that `tdjson.dll`
(and the bundled OpenSSL/zlib DLLs) imports:

| Kind | Examples | Handling |
|---|---|---|
| API set | `api-ms-win-crt-runtime-l1-1-0.dll`, `ext-ms-*` | Virtual names resolved by the Windows loader. Not files; never bundled or downloaded. |
| UCRT | `ucrtbase.dll` | OS component on Windows 10+ (the minimum supported version). |
| VC++ runtime | `vcruntime140*.dll`, `msvcp140*.dll` | Redistributable: bundled app-local from Visual Studio's `Microsoft.VC14x.CRT`. The package step fails if it is not next to the exe. |
| Bundled / System32 | `libssl-3-x64.dll`, `z.dll`, `kernel32.dll` | Accepted. |
| Anything else | third-party DLL not shipped | **Always an error.** |

Tests: `scripts/native/Test-WindowsDependencies.ps1` (run in the CI
*workflow-lint* job).

## Where to find artifacts

GitHub → **Actions** → pick the run → **Artifacts** section at the bottom →
download. Artifacts are kept 14 days.

## Your Git steps (PowerShell)

Run inside the folder that should become the repository root (the folder that
contains `pubspec.yaml`). Replace `C:\path\to\Cloudora` with your folder.

```powershell
cd C:\path\to\Cloudora
git status
```

**If the folder is not yet a Git repository:**

```powershell
git init -b main
git remote add origin https://github.com/sha-00ain/Cloudora.git
git add .
git commit -m "Phase 0+1: foundation and Telegram sign-in"
git push -u origin main
```

**If you already have commits / the GitHub repo is not empty:** do not delete
`.git`. Extract the new files over your folder (same names are replaced;
nothing else is deleted), then:

```powershell
git pull --rebase origin main
git add .
git commit -m "Phase 0+1: foundation and Telegram sign-in"
git push
```

If `git pull` reports conflicts or `git push` is rejected, stop and send the
message; do **not** use `git push --force`.

Preserve: `.git/`, and any file you created yourself (for example a private
`.env`; it is ignored by Git and never needed for builds).

## If CI fails

1. Open the failed run and the first red step (not the last).
2. Copy that step's log (scroll to the first `error`) and send it with the
   workflow name. Do not include secrets; api_hash values are masked.
3. Typical first-run issues to expect: formatting (apply the patch), an
   analyzer error in code that was never compiled, native build prerequisites.

## pubspec.lock

Not committed (could not be generated offline). After the first green **CI**
run, download the `pubspec-lock` artifact, put `pubspec.lock` in the repo root
and commit it; remove `pubspec.lock` from `.gitignore` if you ever add it there.

## Versioning, signing, release

Version lives in `pubspec.yaml` (`0.1.0+1`); `AppConfig.appVersion` defaults to
the same value (a test checks this). Android signing and Windows installer
packaging are **not** implemented (Phase 7). No GitHub Release is created
automatically.


## Releasing (Phase 7)
See `docs/VERSIONING.md`, `docs/SIGNING.md` and the **Release** workflow (manual). It never publishes:
it creates a *draft* GitHub Release for you to review. Rotate/store signing material only as described
in `docs/SIGNING.md`.

## Storage quota for artifacts

Artifacts count against the repository's GitHub Actions storage. Build artifacts (APK, Windows ZIP)
are kept for 2 days, small reports for 3 days, release artifacts for 30 days. If an upload fails
with "Artifact storage quota has been hit": delete old artifacts in Actions -> (a run) -> Artifacts,
or wait 6-12 hours for the usage to be recalculated, then run the workflow again.

**CI** is started by hand (and on pull requests), not by every push, so it does not use up minutes
and storage on code that Auto-format has not yet formatted.
