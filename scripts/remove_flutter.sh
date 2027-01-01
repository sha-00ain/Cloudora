#!/usr/bin/env bash
# Removes the old Flutter app from this repository AND from GitHub in one go.
# Run once from the repo folder:   bash scripts/remove_flutter.sh
# (Keep your own backup of the Flutter code; this deletes it from the working tree and history tip.)
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

paths=(
  lib test android windows build .dart_tool
  pubspec.yaml pubspec.lock analysis_options.yaml l10n.yaml
  .github/workflows/ci.yml .github/workflows/android.yml .github/workflows/windows.yml
  .github/workflows/release.yml .github/workflows/format.yml
  scripts/android
  scripts/ci/generate_platforms.sh scripts/ci/package_windows.ps1
  scripts/ci/obfuscate_hash.py scripts/ci/check_release.sh
)

git rm -r -q --ignore-unmatch -- "${paths[@]}"
rm -rf "${paths[@]}"

git add -A
if git diff --cached --quiet; then
  echo "Nothing left to remove."
else
  git commit -q -m "Remove the Flutter app (Rust and Kotlin clients only)"
fi
git push
echo "Done: Flutter removed locally and on GitHub. Rust + Android builds start automatically."
