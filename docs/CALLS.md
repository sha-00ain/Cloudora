# Calls (Phase 32) - status and options

**Status: not built.** This is a deliberate decision, not an oversight.

## Why
Telegram calls have two parts:
1. **Signalling** (start, accept, decline, end, encryption keys, relay servers). TDLib provides this
   (`createCall`, `acceptCall`, `discardCall`, `updateCall`).
2. **The media engine** that captures the microphone/camera, encodes, encrypts and streams audio/video
   (Telegram's `tgcalls`, based on a WebRTC fork, plus `libtgvoip` for older calls). This is a **separate large C++ library**,
   not part of TDLib. Group calls and video chats use a different WebRTC-based protocol again.

Without part 2 a call would ring and never carry sound. Building part 2 for Android (arm64) and Windows (x64) means
cross-compiling WebRTC, writing JNI/FFI bridges, audio device handling, echo cancellation and permissions. That cannot be
written or verified without a real device and is far outside what can be done blind in this environment. A half-working
call feature would also risk dropped calls for the user's real contacts.

## What already works
Call records (missed, declined, duration) are shown as text in chats (second round).

## Options (you decide)
* **A. Stay without calls (recommended for now).** Use the official Telegram app for calls; Cloudora stays Drive + messaging.
* **B. Open the official app. (Implemented: "Call in Telegram" in the chat menu.)** A "Call in Telegram" button that opens the person's chat in the official app with a `tg://` link.
  Small, safe. It cannot start the call itself (Telegram offers no link for that).
* **C. Full calls.** Only with a developer who can build tgcalls/WebRTC for both platforms and test on real devices;
  expect several phases and a much larger app.

## Licence check (done 2026-11-24, from the upstream repositories)
* `TelegramMessenger/tgcalls`: **LGPL-3.0** (LICENSE file read). Allowed as a separate dynamic library with a notice and the
  ability to relink; copying code into the app itself would make the app LGPL-bound.
* `desktop-app/tg_owt` (Telegram's WebRTC fork, the CMake-buildable one; `TelegramMessenger/tg_owt` does not exist):
  **BSD-3-Clause** (WebRTC licence). Submodules: libyuv, crc32c, abseil-cpp, libsrtp (all permissive; to be re-checked at build time).
* Telegram Android / Desktop and their forks (Forkgram, AyuGram, ...) are **GPL**: nothing is copied from them.

## What building option C would involve (not started)
1. CI job that builds tg_owt (+ its dependencies: openssl, opus, ffmpeg subset, ...) and tgcalls for Android arm64 with the NDK.
2. A small C++ wrapper exposing a C API (create instance, feed signalling data, set mute, stop), loaded by Dart FFI as its own `.so`.
3. Dart: map TDLib `updateCall` (servers, key, protocol, `updateNewCallSignalingData`) to that wrapper; ringing UI; microphone permission; foreground service.
4. Real-phone testing of audio, echo and call setup; Windows afterwards.
The wrapper API cannot be checked against the engine without building it, so step 1 is the first thing that must succeed.

## Status (2026-11-24): Option C is written, not yet built or tested
Written: `native/calls/` (C API over tgcalls, AAudio audio, OpenH264 stand-ins), `scripts/native/build_calls_android.sh`
(OpenSSL, Opus, libvpx, FFmpeg, tg_owt, tgcalls -> `libcloudora_calls.so`), the CI switch `with_calls`
(CI -> Run workflow -> tick "with_calls"), `scripts/android/CallService.kt` (foreground service), Dart:
`lib/data/io/call_engine.dart` (FFI), `lib/domain/calls/*`, `lib/integrations/telegram/tdlib_call_gateway.dart`,
`lib/features/calls/*` (controller, call screen).
Without `with_calls` the library is absent and the app falls back to "Call in Telegram".
What to expect on the first run: the engine build will probably fail at some step (a configure flag, a missing header,
an undefined symbol listed by the script). Send the log; each failure is a small fix. After it builds, test a call
between two phones: ringing, audio both ways, mute, speaker, hang up from either side, background (notification), emoji match.
LGPL: the library is separate and replaceable; keep `native/calls/` and `scripts/native/build_calls_android.sh` published with releases.
