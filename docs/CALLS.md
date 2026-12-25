# Calls - status and options

**Status (Phase 35l): written, never compiled or run.** The sandbox that wrote this has no Flutter, Dart, NDK,
MSVC or device, so none of the native or Dart call code below has been built, analysed or tested. The first CI run with
`with_calls` ticked will very likely need small fixes; send the log.

| Call type | Android arm64 | Windows x64 |
|---|---|---|
| 1:1 voice (tgcalls) | written (`libcloudora_calls.so`) | written (`cloudora_calls.dll`) |
| 1:1 video | written; camera via the `camera` plugin | written; Windows webcam captured natively (Media Foundation) |
| Group / voice chat (tgcalls `GroupInstanceCustomImpl` + TDLib `joinVideoChat`) | written (audio only) | written (audio only) |
| Group video (camera send + receive; VP8) | written | written (Windows webcam via Media Foundation) |
| Group screen sharing (separate tgcalls instance, `startGroupCallScreenSharing`) | written (MediaProjection service, <= 720 px, ~8 fps) | written (GDI grab of the main monitor or one chosen window via PrintWindow, <= 1280 px, ~8 fps) |
| Live stream (RTMP) | server address + key for OBS (`getVideoChatRtmpUrl`) | same |
| Watching someone else's RTMP live stream | not possible: TDLib has no stream-segment API | same |

How to build: CI -> Run workflow -> tick `with_calls` (full edition only). Android: `scripts/native/build_calls_android.sh`.
Windows: `scripts/native/build_calls_windows.ps1` (vcpkg `x64-windows-static-md` for OpenSSL/Opus/FFmpeg/libvpx/OpenH264,
tg_owt via CMake, then tgcalls + `native/calls` wrapper). The Windows DLL is copied next to `cloudora.exe` only when it was built.
Without the library the app falls back to "Call in Telegram" and no voice-chat entry is shown.

Windows camera: `camera_windows` has no image stream, so `native/calls/camera_win.h` opens the first webcam with Media Foundation
(RGB32 via the source reader's video processing) and pushes BGRA frames into the same capturers; the self-view is polled from the DLL (`cc_video_preview` / `cg_camera_preview`, BGRA, <= 320 px, ~10 fps).
System audio: `native/calls/loopback_win.h` captures the default output device (WASAPI loopback, resampled to 48 kHz mono) and serves it as the microphone of the screen-share instance through tgcalls' `FakeAudioDeviceModule` (engine mode `screenAudio`, tick "Also share computer sound" in the picker).

Group video: adding the camera to a voice chat you already joined means leaving and joining again with a new payload (Telegram announces
video in the join payload), so the audio drops for a moment; once joined with video, camera on/off only toggles `toggleGroupCallIsMyVideoEnabled`.
Screen sharing needs a second tgcalls instance because Telegram treats the screen as its own source. On Windows screen share prefers H.264 (real OpenH264 is linked) and falls back to VP8; Android has no H.264 encoder (stand-ins), VP8 only. Note: OpenH264 built from source does not carry Cisco's patent licence; check this before distributing widely.

Group call flow: `cg_start` -> `cg_emit_join` (payload) -> TDLib `joinVideoChat` -> `cg_set_join_response`; people come from
`updateGroupCallParticipant`; the speaking ring is matched by audio source id. See `lib/features/calls/group_call_controller.dart`.

LGPL-3.0 (tgcalls): the DLL/.so is separate and replaceable; keep `native/calls/` and both build scripts published with releases.

# Original background notes (Phase 32)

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

## Earlier status note (2026-11-24)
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
