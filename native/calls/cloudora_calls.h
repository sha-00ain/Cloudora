// Cloudora call engine: a very small C API over Telegram's tgcalls library
// (LGPL-3.0, built as this separate shared library so it can be replaced).
// Voice only. Loaded by Dart FFI (lib/data/io/call_engine.dart).
#ifndef CLOUDORA_CALLS_H
#define CLOUDORA_CALLS_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define CC_EXPORT __attribute__((visibility("default")))

// State values passed to the state callback (same order as tgcalls::State).
enum {
  CC_STATE_WAIT_INIT = 0,
  CC_STATE_WAIT_INIT_ACK = 1,
  CC_STATE_ESTABLISHED = 2,
  CC_STATE_FAILED = 3,
  CC_STATE_RECONNECTING = 4,
};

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
// Stops and frees the call. Blocks until the engine has stopped. After it
// returns no callback fires any more.
CC_EXPORT void cc_stop(void* call);

#ifdef __cplusplus
}
#endif
#endif
