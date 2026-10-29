#!/usr/bin/env bash
# Fails when the working tree looks like it contains secrets or session
# material. Heuristic: it catches the common mistakes, it is not a guarantee.
#
# usage: scripts/ci/check_no_secrets.sh [directory]   (default: repo root)
set -euo pipefail

DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
cd "$DIR"

status=0
report() { echo "::error::$1" >&2; status=1; }

# Files that must never be present at all.
while IFS= read -r f; do
  report "Forbidden file present: $f"
done < <(find . \( -path ./.git -o -path ./native/src -o -path ./.dart_tool -o -path ./build \) -prune -o \
  -type f \( -name '*.keystore' -o -name '*.jks' -o -name 'key.properties' \
  -o -name '*.session' -o -name '*.session-journal' -o -name 'td.binlog' \
  -o -name '.env' -o -name '.env.*' ! -name '.env.example' -o -name '*.pem' -o -name '*.p12' -o -name '*.pfx' \) -print)

# Content patterns (extended regex).
PATTERNS=(
  # Telegram api_hash: 32 hex characters assigned to something hash-like.
  "api_?hash[\"']?[[:space:]]*[:=][[:space:]]*[\"'][0-9a-fA-F]{32}[\"']"
  # Telegram bot token.
  "[0-9]{8,10}:[A-Za-z0-9_-]{35}"
  # Private keys.
  "-----BEGIN ([A-Z]+ )?PRIVATE KEY-----"
  # Hard-coded dart-define values that look real.
  "CLOUDORA_API_HASH=[0-9a-fA-F]{32}"
)
for p in "${PATTERNS[@]}"; do
  if grep -rEn --binary-files=without-match \
      --exclude-dir=.git --exclude-dir=native --exclude-dir=.dart_tool --exclude-dir=build \
      --exclude=check_no_secrets.sh -e "$p" . ; then
    report "Possible secret matches pattern: $p"
  fi
done

if [ "$status" -eq 0 ]; then
  echo "No secrets or session files found."
fi
exit "$status"
