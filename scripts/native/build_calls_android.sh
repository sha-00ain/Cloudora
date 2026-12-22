#!/usr/bin/env bash
# Builds libcloudora_calls.so (arm64-v8a): the voice-call engine.
#
#   OpenSSL, Opus, libvpx, FFmpeg (static, minimal)  -> prefix
#   tg_owt (Telegram's WebRTC, BSD-3-Clause)          -> static archives
#   tgcalls (LGPL-3.0) + native/calls wrapper         -> libcloudora_calls.so
#
# Output: <out>/arm64-v8a/libcloudora_calls.so (+ BUILD_INFO.txt, SHA256SUMS)
# Everything is built from pinned upstream sources (native/pins.env). The
# result is a SEPARATE shared library so the LGPL-3.0 tgcalls code can be
# replaced by the user (see docs/CALLS.md and THIRD_PARTY_NOTICES.md).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/native/pins.env"

fail() { echo "::error::$*" >&2; exit 1; }

OUT_DIR="${1:-$ROOT/native/out/calls-android}"
WORK="$ROOT/native/src/calls"
PREFIX="$WORK/prefix"
JOBS="$(nproc)"
API="$ANDROID_CALLS_API_LEVEL"

SDK="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}"
[ -n "$SDK" ] && [ -d "$SDK/ndk" ] || fail "Android SDK/NDK not found (set ANDROID_SDK_ROOT)."
NDK_VERSION="$(ls -1 "$SDK/ndk" | sort -V | tail -n 1)"
NDK="$SDK/ndk/$NDK_VERSION"
LLVM_BIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"
TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake"
[ -f "$TOOLCHAIN_FILE" ] || fail "NDK toolchain file missing: $TOOLCHAIN_FILE"
echo "Using Android NDK $NDK_VERSION, API $API"

for tool in git cmake ninja make curl tar perl; do
  command -v "$tool" >/dev/null 2>&1 || fail "Required tool '$tool' is missing."
done

export CC="$LLVM_BIN/aarch64-linux-android${API}-clang"
export CXX="$LLVM_BIN/aarch64-linux-android${API}-clang++"
export AR="$LLVM_BIN/llvm-ar"
export RANLIB="$LLVM_BIN/llvm-ranlib"
export STRIP="$LLVM_BIN/llvm-strip"
export NM="$LLVM_BIN/llvm-nm"
export PATH="$LLVM_BIN:$PATH"
export ANDROID_NDK_ROOT="$NDK"

mkdir -p "$WORK" "$PREFIX/include" "$PREFIX/lib"

fetch_git() { # url ref dir [commit|tag]
  local url="$1" ref="$2" dir="$3"
  if [ ! -d "$dir/.git" ]; then
    git init -q "$dir"
    git -C "$dir" remote add origin "$url"
  fi
  git -C "$dir" fetch --depth 1 origin "$ref"
  git -C "$dir" checkout -q --detach FETCH_HEAD
}

# ---- OpenSSL --------------------------------------------------------------
if [ ! -f "$PREFIX/lib/libcrypto.a" ]; then
  echo "== OpenSSL $OPENSSL_TAG"
  rm -rf "$WORK/openssl"; mkdir -p "$WORK/openssl"
  curl -fsSL "https://github.com/openssl/openssl/releases/download/$OPENSSL_TAG/$OPENSSL_TAG.tar.gz" \
    | tar -xz -C "$WORK/openssl" --strip-components=1
  ( cd "$WORK/openssl"
    ./Configure android-arm64 -D__ANDROID_API__="$API" no-shared no-tests no-apps no-docs \
      --prefix="$PREFIX" --libdir=lib
    make -j"$JOBS" build_libs
    make install_dev )
fi

# ---- Opus -----------------------------------------------------------------
if [ ! -f "$PREFIX/lib/libopus.a" ]; then
  echo "== Opus $OPUS_VERSION"
  rm -rf "$WORK/opus"; mkdir -p "$WORK/opus"
  curl -fsSL "https://github.com/xiph/opus/releases/download/v$OPUS_VERSION/opus-$OPUS_VERSION.tar.gz" \
    | tar -xz -C "$WORK/opus" --strip-components=1
  cmake -S "$WORK/opus" -B "$WORK/opus/build" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN_FILE" -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM="android-$API" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
    -DBUILD_SHARED_LIBS=OFF -DOPUS_BUILD_PROGRAMS=OFF -DOPUS_BUILD_TESTING=OFF
  cmake --build "$WORK/opus/build" -j"$JOBS"
  cmake --install "$WORK/opus/build"
  [ -f "$PREFIX/lib/libopus.a" ] || fail "libopus.a was not produced."
fi

# ---- libvpx (generic build: no hand-written assembly, video is not used) --
if [ ! -f "$PREFIX/lib/libvpx.a" ]; then
  echo "== libvpx $LIBVPX_TAG"
  fetch_git https://github.com/webmproject/libvpx.git "refs/tags/$LIBVPX_TAG" "$WORK/libvpx"
  ( cd "$WORK/libvpx"
    LD="$CC" ./configure --target=generic-gnu --prefix="$PREFIX" \
      --enable-vp8 --enable-vp9 --enable-pic --enable-static --disable-shared \
      --disable-examples --disable-tools --disable-docs --disable-unit-tests \
      --disable-runtime-cpu-detect --disable-webm-io --disable-libyuv
    make -j"$JOBS"
    make install )
  [ -f "$PREFIX/lib/libvpx.a" ] || fail "libvpx.a was not produced."
fi

# ---- FFmpeg (only the pieces tg_owt links; nothing is demuxed or encoded) -
if [ ! -f "$PREFIX/lib/libavcodec.a" ]; then
  echo "== FFmpeg $FFMPEG_TAG"
  fetch_git https://github.com/FFmpeg/FFmpeg.git "refs/tags/$FFMPEG_TAG" "$WORK/ffmpeg"
  ( cd "$WORK/ffmpeg"
    ./configure --prefix="$PREFIX" --enable-cross-compile --target-os=android --arch=aarch64 \
      --cc="$CC" --cxx="$CXX" --ar="$AR" --ranlib="$RANLIB" --strip="$STRIP" --nm="$NM" \
      --enable-static --disable-shared --enable-pic --disable-asm \
      --disable-everything --enable-decoder=h264 --enable-parser=h264 \
      --disable-programs --disable-doc --disable-network --disable-debug --disable-avdevice \
      --disable-autodetect
    make -j"$JOBS"
    make install )
  [ -f "$PREFIX/lib/libavcodec.a" ] || fail "FFmpeg libraries were not produced."
fi

# ---- OpenH264 headers only (the library itself is replaced by stubs) ------
if [ ! -f "$PREFIX/include/wels/codec_api.h" ]; then
  echo "== OpenH264 headers $OPENH264_TAG"
  fetch_git https://github.com/cisco/openh264.git "refs/tags/$OPENH264_TAG" "$WORK/openh264"
  mkdir -p "$PREFIX/include/wels"
  cp "$WORK/openh264/codec/api/wels/"*.h "$PREFIX/include/wels/"
fi

# ---- libjpeg-turbo (libyuv inside tg_owt wants the headers and the library) ---
if [ ! -f "$PREFIX/lib/libjpeg.a" ]; then
  echo "== libjpeg-turbo $LIBJPEG_TURBO_VERSION"
  rm -rf "$WORK/libjpeg"; mkdir -p "$WORK/libjpeg"
  curl -fsSL "https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/$LIBJPEG_TURBO_VERSION/libjpeg-turbo-$LIBJPEG_TURBO_VERSION.tar.gz" \
    | tar -xz -C "$WORK/libjpeg" --strip-components=1
  cmake -S "$WORK/libjpeg" -B "$WORK/libjpeg/build" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN_FILE" -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM="android-$API" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
    -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_TURBOJPEG=OFF -DWITH_JAVA=OFF
  cmake --build "$WORK/libjpeg/build" -j"$JOBS"
  cmake --install "$WORK/libjpeg/build"
  [ -f "$PREFIX/lib/libjpeg.a" ] || fail "libjpeg.a was not produced."
fi

# ---- tg_owt ---------------------------------------------------------------
OWT="$WORK/tg_owt"
OWT_BUILD="$WORK/tg_owt-build"
if [ ! -f "$OWT_BUILD/.done" ]; then
  echo "== tg_owt $TG_OWT_COMMIT"
  fetch_git https://github.com/desktop-app/tg_owt.git "$TG_OWT_COMMIT" "$OWT"
  git -C "$OWT" submodule update --init --depth 1 --recursive
  rm -rf "$OWT_BUILD"
  COMMON="-DWEBRTC_LINUX -I$PREFIX/include -I$PREFIX/include/opus"
  cmake -S "$OWT" -B "$OWT_BUILD" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN_FILE" -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM="android-$API" \
    -DANDROID_STL=c++_static -DCMAKE_BUILD_TYPE=Release -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
    -DTG_OWT_SPECIAL_TARGET=android -DTG_OWT_USE_X11=OFF -DTG_OWT_USE_PIPEWIRE=OFF \
    -DTG_OWT_BUILD_AUDIO_BACKENDS=OFF \
    -DTG_OWT_OPENSSL_INCLUDE_PATH="$PREFIX/include" -DTG_OWT_OPUS_INCLUDE_PATH="$PREFIX/include/opus" \
    -DTG_OWT_FFMPEG_INCLUDE_PATH="$PREFIX/include" -DTG_OWT_LIBVPX_INCLUDE_PATH="$PREFIX/include" \
    -DTG_OWT_OPENH264_INCLUDE_PATH="$PREFIX/include" \
    -DTG_OWT_LIBJPEG_INCLUDE_PATH="$PREFIX/include" \
    -DCMAKE_C_FLAGS="$COMMON" -DCMAKE_CXX_FLAGS="$COMMON"
  cmake --build "$OWT_BUILD" -j"$JOBS"
  touch "$OWT_BUILD/.done"
fi

# ---- tgcalls + wrapper -> libcloudora_calls.so ----------------------------
echo "== tgcalls $TGCALLS_COMMIT + Cloudora wrapper"
fetch_git https://github.com/TelegramMessenger/tgcalls.git "$TGCALLS_COMMIT" "$WORK/tgcalls"
grep -q "GNU LESSER GENERAL PUBLIC LICENSE" "$WORK/tgcalls/LICENSE" \
  || fail "tgcalls LICENSE is not the LGPL any more: review before shipping."

echo "== rnnoise $RNNOISE_TAG"
fetch_git https://github.com/xiph/rnnoise.git "refs/tags/$RNNOISE_TAG" "$WORK/rnnoise"
[ -f "$WORK/rnnoise/include/rnnoise.h" ] || fail "rnnoise.h is missing from the rnnoise checkout."

BUILD="$WORK/calls-build"
rm -rf "$BUILD"
cmake -S "$ROOT/native/calls" -B "$BUILD" -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN_FILE" -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM="android-$API" \
  -DANDROID_STL=c++_static -DCMAKE_BUILD_TYPE=Release \
  -DTGCALLS_DIR="$WORK/tgcalls" -DRNNOISE_DIR="$WORK/rnnoise" -DOWT_SRC="$OWT" -DOWT_BUILD="$OWT_BUILD" -DDEPS_PREFIX="$PREFIX"
cmake --build "$BUILD" -j"$JOBS"

LIB="$BUILD/libcloudora_calls.so"
[ -f "$LIB" ] || fail "Build finished but $LIB does not exist."
"$STRIP" --strip-unneeded "$LIB"

# ---- verify ----------------------------------------------------------------
echo "Checking exported symbols..."
# Capture nm first: `nm | grep -q` under pipefail dies with SIGPIPE once grep matches.
EXPORTED="$("$NM" -D --defined-only "$LIB")"
for sym in cc_max_layer cc_versions cc_start cc_signal_in cc_set_mute cc_free cc_stop; do
  grep -qE " T $sym\$" <<<"$EXPORTED" || fail "libcloudora_calls.so does not export $sym."
done
echo "Checking for unresolved symbols that should have been linked in..."
if "$NM" -D -u "$LIB" | grep -E ' (Wels|av_|avcodec_|sws_|swr_|vpx_|opus_|SSL_|EVP_|OPENSSL_|_ZN(4absl|6webrtc|3rtc|8tgcalls))'; then
  fail "libcloudora_calls.so has unresolved symbols (listed above); a dependency is missing from the link."
fi
echo "Dynamic dependencies:"
"$LLVM_BIN/llvm-readelf" -d "$LIB" | grep NEEDED || true
if "$LLVM_BIN/llvm-readelf" -d "$LIB" | grep NEEDED | grep -E 'libc\+\+_shared|libssl|libcrypto'; then
  fail "libcloudora_calls.so depends on a shared C++ runtime / OpenSSL the APK would not contain."
fi

mkdir -p "$OUT_DIR/$ANDROID_ABI"
cp "$LIB" "$OUT_DIR/$ANDROID_ABI/libcloudora_calls.so"
( cd "$OUT_DIR" && sha256sum "$ANDROID_ABI/libcloudora_calls.so" > SHA256SUMS )
cat > "$OUT_DIR/BUILD_INFO.txt" <<EOF
libcloudora_calls.so
tg_owt   $TG_OWT_COMMIT (BSD-3-Clause)
tgcalls  $TGCALLS_COMMIT (LGPL-3.0)
openssl  $OPENSSL_TAG, opus $OPUS_VERSION, ffmpeg $FFMPEG_TAG, libvpx $LIBVPX_TAG
ndk      $NDK_VERSION, api $API
EOF
cat "$OUT_DIR/BUILD_INFO.txt" "$OUT_DIR/SHA256SUMS"
