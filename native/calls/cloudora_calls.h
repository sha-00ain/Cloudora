// Cloudora call engine: a very small C API over Telegram's tgcalls library
// (LGPL-3.0, built as this separate shared library so it can be replaced).
// Voice only. Loaded by Dart FFI (lib/data/io/call_engine.dart).
#ifndef CLOUDORA_CALLS_H
#define CLOUDORA_CALLS_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#ifdef _WIN32
#define CC_EXPORT __declspec(dllexport)
#else
#define CC_EXPORT __attribute__((visibility("default")))
#endif

// State values passed to the state callback (same order as tgcalls::State).
enum {
  CC_STATE_WAIT_INIT = 0,
  CC_STATE_WAIT_INIT_ACK = 1,
  CC_STATE_ESTABLISHED = 2,
  CC_STATE_FAILED = 3,
  CC_STATE_RECONNECTING = 4,
};

// Remote video: `rgba` is a copy of one frame (width x height, 4 bytes per
// pixel, R,G,B,A) owned by the receiver: release it with cc_free().
typedef void (*cc_video_cb)(int64_t user, int32_t width, int32_t height, uint8_t* rgba);
// The other side's state changed: audio 0 = muted, 1 = active;
// video 0 = off, 1 = paused, 2 = on.
typedef void (*cc_media_cb)(int64_t user, int32_t audio, int32_t video);

// Callbacks may be called from any thread.
typedef void (*cc_state_cb)(int64_t user, int32_t state);
// `data` is a copy owned by the receiver: release it with cc_free().
typedef void (*cc_signal_cb)(int64_t user, uint8_t* data, int32_t length);

// Highest call layer and the supported protocol versions ("2.4.4,5.0.0", ...).
CC_EXPORT int32_t cc_max_layer(void);
CC_EXPORT int32_t cc_versions(char* out, int32_t capacity);

// Starts a call. `config_json` is built by call_engine.dart (see that file
// and cloudora_calls.cpp for the exact fields). Returns an opaque handle, or
// 0 with a message in `error`.
CC_EXPORT void* cc_start(const char* config_json, cc_state_cb on_state,
                         cc_signal_cb on_signal, int64_t user, char* error,
                         int32_t error_capacity);

// Signalling bytes that arrived from the other side (updateNewCallSignalingData).
CC_EXPORT void cc_signal_in(void* call, const uint8_t* data, int32_t length);
CC_EXPORT void cc_set_mute(void* call, int32_t muted);
CC_EXPORT void cc_free(void* pointer);

// Video (optional; config_json may carry "video": true to start with the camera on).
CC_EXPORT void cc_set_video_callbacks(void* call, cc_video_cb on_frame, cc_media_cb on_media);
// Starts or stops sending the local camera. Frames are pushed with cc_video_push.
CC_EXPORT void cc_video_enable(void* call, int32_t enabled);
// Windows: native camera capture (Media Foundation). Returns 1 when opened.
CC_EXPORT int32_t cc_video_grab_start(void* call);
CC_EXPORT void cc_video_grab_stop(void* call);
CC_EXPORT int32_t cc_video_preview(void* call, uint8_t* out, int32_t capacity, int32_t* width,
                                   int32_t* height);
// One camera frame in Android YUV_420_888 layout (uv_pixel_stride 1 = planar,
// 2 = interleaved). `rotation` is 0, 90, 180 or 270 (clockwise, to show upright).
CC_EXPORT void cc_video_push(void* call, const uint8_t* y, int32_t y_stride,
                             const uint8_t* u, int32_t u_stride, const uint8_t* v,
                             int32_t v_stride, int32_t uv_pixel_stride, int32_t width,
                             int32_t height, int32_t rotation);
// Stops and frees the call. Blocks until the engine has stopped. After it
// returns no callback fires any more.
CC_EXPORT void cc_stop(void* call);

// ---- Group voice chats (tgcalls group engine, RTC mode) -------------------
// Flow: cg_start -> cg_emit_join (payload goes to Telegram's joinVideoChat) ->
// cg_set_join_response (Telegram's answer) -> audio flows.
typedef void (*cg_state_cb)(int64_t user, int32_t connected);
// `json` is a copy owned by the receiver: release it with cc_free().
typedef void (*cg_join_cb)(int64_t user, uint32_t ssrc, uint8_t* json, int32_t length);
typedef void (*cg_level_cb)(int64_t user, uint32_t ssrc, float level, int32_t speaking);

// A decoded remote frame of `endpoint` (RGBA). Both `endpoint` and `rgba` are
// copies owned by the receiver: release each with cc_free().
typedef void (*cg_frame_cb)(int64_t user, char* endpoint, int32_t width, int32_t height,
                            uint8_t* rgba);

// mode: audio only, audio + camera video (receives video too), or a send-only
// screen-sharing instance (Telegram treats the screen as its own source).
// CG_MODE_SCREEN_AUDIO (Windows): screen share that also carries the computer's sound.
enum { CG_MODE_AUDIO = 0, CG_MODE_VIDEO = 1, CG_MODE_SCREEN = 2, CG_MODE_SCREEN_AUDIO = 3 };

CC_EXPORT void* cg_start(cg_state_cb on_state, cg_level_cb on_level, int64_t user, int32_t mode,
                         char* error, int32_t error_capacity);
CC_EXPORT void cg_set_frame_callback(void* group, cg_frame_cb on_frame);
CC_EXPORT void cg_camera_enable(void* group, int32_t enabled);
CC_EXPORT void cg_camera_push(void* group, const uint8_t* y, int32_t y_stride, const uint8_t* u,
                              int32_t u_stride, const uint8_t* v, int32_t v_stride,
                              int32_t uv_pixel_stride, int32_t width, int32_t height,
                              int32_t rotation);
CC_EXPORT void cg_screen_push(void* group, const uint8_t* data, int32_t stride, int32_t width,
                              int32_t height, int32_t format);
CC_EXPORT int32_t cg_screen_grab_start(void* group, int64_t window);
CC_EXPORT void cg_screen_grab_stop(void* group);
CC_EXPORT int32_t cg_camera_grab_start(void* group);
CC_EXPORT void cg_camera_grab_stop(void* group);
CC_EXPORT int32_t cg_camera_preview(void* group, uint8_t* out, int32_t capacity, int32_t* width,
                                    int32_t* height);
CC_EXPORT int32_t cg_window_list(char* out, int32_t capacity);
CC_EXPORT void cg_set_video_channels(void* group, const char* json);
CC_EXPORT void cg_emit_join(void* group, cg_join_cb on_join);
CC_EXPORT void cg_set_join_response(void* group, const char* json);
CC_EXPORT void cg_set_muted(void* group, int32_t muted);
CC_EXPORT void cg_remove_ssrc(void* group, uint32_t ssrc);
CC_EXPORT void cg_set_volume(void* group, uint32_t ssrc, double volume);
// Blocks until the engine has stopped; no callback fires afterwards.
CC_EXPORT void cg_stop(void* group);

#ifdef __cplusplus
}
#endif
#endif
