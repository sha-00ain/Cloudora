#!/usr/bin/env bash
# Builds libtdjson.so (arm64-v8a) from the pinned TDLib commit.
#
# Uses TDLib's own, official example/android scripts (JSON interface,
# static OpenSSL, static libc++), restricted to one ABI so CI stays fast.
# Output: <out>/arm64-v8a/libtdjson.so  (+ BUILD_INFO.txt, SHA256SUMS)
#
# Requirements (installed by the workflow): Android SDK + NDK, JDK, gperf,
# php-cli, perl, make, cmake, ninja, curl/wget.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/native/pins.env"

fail() { echo "::error::$*" >&2; exit 1; }

OUT_DIR="${1:-$ROOT/native/out/android}"
SRC_DIR="$ROOT/native/src/td"
OPENSSL_DIR="$ROOT/native/src/openssl-android"

SDK="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}"
[ -n "$SDK" ] && [ -d "$SDK/ndk" ] || fail "Android SDK/NDK not found (set ANDROID_SDK_ROOT)."
NDK_VERSION="$(ls -1 "$SDK/ndk" | sort -V | tail -n 1)"
[ -n "$NDK_VERSION" ] || fail "No NDK installed under $SDK/ndk."
LLVM_BIN="$SDK/ndk/$NDK_VERSION/toolchains/llvm/prebuilt/linux-x86_64/bin"
echo "Using Android NDK $NDK_VERSION"

for tool in git gperf php perl make java jar javadoc cmake ninja; do
  command -v "$tool" >/dev/null 2>&1 || fail "Required tool '$tool' is missing."
done

# ---- fetch the exact pinned TDLib commit -------------------------------
mkdir -p "$ROOT/native/src"
if [ ! -d "$SRC_DIR/.git" ]; then
  git init -q "$SRC_DIR"
  git -C "$SRC_DIR" remote add origin https://github.com/tdlib/td.git
fi
git -C "$SRC_DIR" fetch --depth 1 origin "$TDLIB_COMMIT"
git -C "$SRC_DIR" checkout -q --detach FETCH_HEAD
ACTUAL_COMMIT="$(git -C "$SRC_DIR" rev-parse HEAD)"
[ "$ACTUAL_COMMIT" = "$TDLIB_COMMIT" ] || fail "TDLib checkout is $ACTUAL_COMMIT, expected $TDLIB_COMMIT."
grep -q "project(TDLib VERSION $TDLIB_VERSION " "$SRC_DIR/CMakeLists.txt" \
  || fail "TDLib CMakeLists.txt does not declare version $TDLIB_VERSION."

EX="$SRC_DIR/example/android"

# ---- OpenSSL (one ABI only) ---------------------------------------------
# TDLib's script builds four ABIs in a hard-coded loop; narrow it to one and
# fail loudly if the line it targets ever changes.
sed -i 's/^for ABI in arm64-v8a armeabi-v7a x86_64 x86 ; do$/for ABI in arm64-v8a ; do/' "$EX/build-openssl.sh"
grep -q '^for ABI in arm64-v8a ; do$' "$EX/build-openssl.sh" \
  || fail "Could not restrict build-openssl.sh to arm64-v8a (upstream script changed?)."

rm -rf "$OPENSSL_DIR"
( cd "$EX" && ./build-openssl.sh "$SDK" "$NDK_VERSION" "$OPENSSL_DIR" "$OPENSSL_TAG" )

# ---- TDLib (JSON interface, static libc++) -------------------------------
( cd "$EX" && ./build-tdlib.sh "$SDK" "$NDK_VERSION" "$OPENSSL_DIR" c++_static JSON \
    "$ANDROID_TDLIB_API_LEVEL" "$ANDROID_ABI" )

LIB="$EX/tdlib/libs/$ANDROID_ABI/libtdjson.so"
[ -f "$LIB" ] || fail "Build finished but $LIB does not exist."

# ---- verify the result ---------------------------------------------------
echo "Checking exported TDLib JSON symbols..."
for sym in td_create_client_id td_send td_receive td_execute; do
  "$LLVM_BIN/llvm-nm" -D --defined-only "$LIB" | grep -qE " T $sym\$" \
    || fail "libtdjson.so does not export $sym."
done

echo "Dynamic dependencies:"
"$LLVM_BIN/llvm-readelf" -d "$LIB" | grep NEEDED || true
if "$LLVM_BIN/llvm-readelf" -d "$LIB" | grep NEEDED | grep -E 'libssl|libcrypto|libc\+\+_shared'; then
  fail "libtdjson.so unexpectedly depends on a shared OpenSSL/libc++ that the APK would not contain."
fi

echo "LOAD segment alignment (informational; 0x4000 = 16 KB pages):"
"$LLVM_BIN/llvm-readelf" -lW "$LIB" | grep -E '^\s+LOAD' || true

# ---- publish to the output directory --------------------------------------
mkdir -p "$OUT_DIR/$ANDROID_ABI"
cp "$LIB" "$OUT_DIR/$ANDROID_ABI/libtdjson.so"
( cd "$OUT_DIR" && sha256sum "$ANDROID_ABI/libtdjson.so" > SHA256SUMS )
{
  echo "TDLib version : $TDLIB_VERSION"
  echo "TDLib commit  : $TDLIB_COMMIT"
  echo "OpenSSL tag   : $OPENSSL_TAG (static)"
  echo "Android NDK   : $NDK_VERSION"
  echo "Platform level: android-$ANDROID_TDLIB_API_LEVEL"
  echo "ABI           : $ANDROID_ABI"
  echo "C++ runtime   : c++_static"
} > "$OUT_DIR/BUILD_INFO.txt"

echo "Done."
cat "$OUT_DIR/BUILD_INFO.txt" "$OUT_DIR/SHA256SUMS"
