#!/usr/bin/env bash
# Pre-release consistency checks. usage: check_release.sh <version>   (e.g. 0.7.0)
# Fails when the requested version, pubspec.yaml, the in-app default and the
# release notes disagree.
set -euo pipefail

VERSION="${1:-}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "::error::Version must look like 1.2.3 (got '$VERSION')."; exit 1; }

PUBSPEC="$(sed -n 's/^version: *\([0-9]*\.[0-9]*\.[0-9]*\)+\([0-9]*\).*/\1/p' pubspec.yaml)"
BUILD="$(sed -n 's/^version: *\([0-9]*\.[0-9]*\.[0-9]*\)+\([0-9]*\).*/\2/p' pubspec.yaml)"
[ -n "$PUBSPEC" ] && [ -n "$BUILD" ] || { echo "::error::pubspec.yaml version must be X.Y.Z+N."; exit 1; }
[ "$PUBSPEC" = "$VERSION" ] || { echo "::error::pubspec.yaml is $PUBSPEC but you asked for $VERSION."; exit 1; }

grep -q "defaultValue: '$VERSION'" lib/app/app_config.dart \
  || { echo "::error::lib/app/app_config.dart default version is not $VERSION."; exit 1; }

NOTES="docs/releases/v$VERSION.md"
[ -s "$NOTES" ] || { echo "::error::Release notes $NOTES are missing or empty."; exit 1; }
grep -q "^## Known limitations" "$NOTES" || { echo "::error::$NOTES must contain a 'Known limitations' section."; exit 1; }

for f in LICENSE docs/PRIVACY.md docs/TERMS.md docs/INSTALL.md docs/TROUBLESHOOTING.md docs/THIRD_PARTY_NOTICES.md; do
  [ -s "$f" ] || { echo "::error::$f is missing."; exit 1; }
done

if git ls-files | grep -Ei '\.(jks|keystore|p12|pfx)$|key\.properties$' | grep -q .; then
  echo "::error::A signing key or key.properties is tracked by Git."; exit 1
fi

echo "Release checks passed for $VERSION (build $BUILD)."
