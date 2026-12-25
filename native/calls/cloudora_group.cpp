#include <algorithm>
#include <atomic>
#include <cstdlib>
#include <cstring>
#include <future>
#include <map>
#include <mutex>
#include <memory>
#include <string>
#include <vector>

#include "StaticThreads.h"
#include "third-party/json11.hpp"
#include "cloudora_calls.h"
#include "group/GroupInstanceCustomImpl.h"
#include "group_video.h"
#include "camera_win.h"
#include "loopback_win.h"
#include "screen_win.h"
#ifdef __ANDROID__
#include "FakeAudioDeviceModule.h"
#include "aaudio_audio.h"
#else
#include "modules/audio_device/include/audio_device.h"
#endif

namespace {

struct Shared {
  std::atomic<bool> alive{true};
};

struct Group {
  std::unique_ptr<tgcalls::GroupInstanceCustomImpl> instance;
  std::shared_ptr<cloudora_group::Capturer> capturer = std::make_shared<cloudora_group::Capturer>();
  std::shared_ptr<std::atomic<bool>> sinks_alive = std::make_shared<std::atomic<bool>>(true);
  std::atomic<cg_frame_cb> on_frame{nullptr};
  int64_t user = 0;
  std::mutex sinks_mutex;
  std::map<std::string, std::shared_ptr<cloudora_group::RgbaSink>> sinks;
#ifdef _WIN32
  std::unique_ptr<cloudora_group::WinScreenGrabber> grabber;
  std::unique_ptr<cloudora_camera::WinCamera> native_camera;
  std::shared_ptr<cloudora_loopback::Loopback> loopback;
#endif
#ifdef __ANDROID__
  cloudora::AudioPair audio;
#endif
  std::shared_ptr<Shared> shared = std::make_shared<Shared>();
};

class NoopTask final : public tgcalls::RequestMediaChannelDescriptionTask {
 public:
  void cancel() override {}
};

void CopyText(char* out, int32_t capacity, const std::string& text) {
  if (out == nullptr || capacity <= 0) return;
  std::strncpy(out, text.c_str(), static_cast<size_t>(capacity) - 1);
  out[capacity - 1] = '\0';
}

}  // namespace

extern "C" {

void* cg_start(cg_state_cb on_state, cg_level_cb on_level, int64_t user, int32_t mode,
               char* error, int32_t error_capacity) {
  auto group = std::make_unique<Group>();
  group->user = user;
  const auto shared = group->shared;
#ifdef __ANDROID__
  group->audio = cloudora::CreateAAudioPair();
#endif

  tgcalls::GroupInstanceDescriptor descriptor;
  descriptor.threads = tgcalls::StaticThreads::getThreads();
  descriptor.config.need_log = false;
  descriptor.networkStateUpdated = [=](tgcalls::GroupNetworkState state) {
    if (shared->alive.load() && on_state) on_state(user, state.isConnected ? 1 : 0);
  };
  descriptor.audioLevelsUpdated = [=](const tgcalls::GroupLevelsUpdate& update) {
    if (!shared->alive.load() || !on_level) return;
    for (const auto& u : update.updates) {
      on_level(user, u.ssrc, u.value.level, u.value.voice ? 1 : 0);
    }
  };
  // Remote audio: tgcalls asks who owns unknown ssrcs; plain audio channels
  // are enough (names come from Telegram's participant list, matched by ssrc).
  descriptor.requestMediaChannelDescriptions =
      [](const std::vector<uint32_t>& ssrcs,
         std::function<void(std::vector<tgcalls::MediaChannelDescription>&&)> done) {
        std::vector<tgcalls::MediaChannelDescription> out;
        for (const auto ssrc : ssrcs) {
          tgcalls::MediaChannelDescription d;
          d.type = tgcalls::MediaChannelDescription::Type::Audio;
          d.audioSsrc = ssrc;
          d.userId = static_cast<int64_t>(ssrc);
          out.push_back(std::move(d));
        }
        done(std::move(out));
        return std::static_pointer_cast<tgcalls::RequestMediaChannelDescriptionTask>(
            std::make_shared<NoopTask>());
      };
  const bool screen = mode == CG_MODE_SCREEN || mode == CG_MODE_SCREEN_AUDIO;
  const bool system_audio = mode == CG_MODE_SCREEN_AUDIO;
  descriptor.initialEnableNoiseSuppression = !screen;
  descriptor.outgoingAudioBitrateKbit = 32;
  if (mode == CG_MODE_VIDEO) {
    descriptor.videoContentType = tgcalls::VideoContentType::Generic;
    descriptor.videoCodecPreferences = {tgcalls::VideoCodecName::VP8};
  } else if (screen) {
    // A second, send-only instance that carries the screen as its own source.
    descriptor.videoContentType = tgcalls::VideoContentType::Screencast;
#ifdef _WIN32
    // Windows links a real OpenH264, so screen share prefers H.264 (sharper text
    // at a lower bitrate) and falls back to VP8. Android has no H.264 encoder.
    descriptor.videoCodecPreferences = {tgcalls::VideoCodecName::H264,
                                        tgcalls::VideoCodecName::VP8};
#else
    descriptor.videoCodecPreferences = {tgcalls::VideoCodecName::VP8};
#endif
    descriptor.disableIncomingChannels = true;
    descriptor.disableAudioInput = !system_audio;
    descriptor.disableOutgoingAudioProcessing = true;
  }
#ifdef __ANDROID__
  tgcalls::FakeAudioDeviceModule::Options options;
  options.samples_per_sec = cloudora::kSampleRate;
  options.num_channels = cloudora::kChannels;
  descriptor.createAudioDeviceModule =
      tgcalls::FakeAudioDeviceModule::Creator(group->audio.renderer, group->audio.recorder, options);
#else
#ifdef _WIN32
  if (system_audio) {
    // Computer sound (WASAPI loopback) is this instance's "microphone".
    group->loopback = std::make_shared<cloudora_loopback::Loopback>();
    group->loopback->Start();
    tgcalls::FakeAudioDeviceModule::Options options;
    options.samples_per_sec = cloudora_loopback::kRate;
    options.num_channels = 1;
    descriptor.createAudioDeviceModule = tgcalls::FakeAudioDeviceModule::Creator(
        std::make_shared<cloudora_loopback::NullRenderer>(),
        std::make_shared<cloudora_loopback::Recorder>(group->loopback), options);
  } else
#endif
  // Windows: WebRTC's own device module (WASAPI).
  descriptor.createAudioDeviceModule = [](webrtc::TaskQueueFactory* factory) {
    return webrtc::AudioDeviceModule::Create(webrtc::AudioDeviceModule::kPlatformDefaultAudio,
                                             factory);
  };
#endif

  group->instance = std::make_unique<tgcalls::GroupInstanceCustomImpl>(std::move(descriptor));
  if (!group->instance) {
    CopyText(error, error_capacity, "the group call engine could not be created");
    return nullptr;
  }
  group->instance->setConnectionMode(tgcalls::GroupConnectionMode::GroupConnectionModeRtc, true,
                                     false);
  group->instance->setIsMuted(!system_audio);
  if (mode == CG_MODE_VIDEO || screen) {
    group->instance->setVideoCapture(group->capturer);
  }
  return group.release();
}

void cg_set_frame_callback(void* handle, cg_frame_cb on_frame) {
  auto* group = static_cast<Group*>(handle);
  if (group != nullptr) group->on_frame.store(on_frame);
}

// Camera on/off. Switch it on before cg_emit_join so the join payload
// announces the video source; later toggles go through Telegram's
// toggleGroupCallIsMyVideoEnabled.
void cg_camera_enable(void* handle, int32_t enabled) {
  auto* group = static_cast<Group*>(handle);
  if (group == nullptr) return;
  group->capturer->setState(enabled ? tgcalls::VideoState::Active : tgcalls::VideoState::Inactive);
}

void cg_camera_push(void* handle, const uint8_t* y, int32_t y_stride, const uint8_t* u,
                    int32_t u_stride, const uint8_t* v, int32_t v_stride, int32_t uv_pixel_stride,
                    int32_t width, int32_t height, int32_t rotation) {
  auto* group = static_cast<Group*>(handle);
  if (group == nullptr || y == nullptr || u == nullptr || v == nullptr) return;
  group->capturer->PushYuv(y, y_stride, u, u_stride, v, v_stride, uv_pixel_stride, width, height,
                           rotation);
}

// One 32-bit frame (format 0: B,G,R,A; 1: R,G,B,A), for screen sharing.
void cg_screen_push(void* handle, const uint8_t* data, int32_t stride, int32_t width,
                    int32_t height, int32_t format) {
  auto* group = static_cast<Group*>(handle);
  if (group == nullptr) return;
  group->capturer->PushRgba(data, stride, width, height, format);
}

// Windows only: grab the primary monitor (window == 0) or one window ourselves.
// Returns 1 when started.
int32_t cg_screen_grab_start(void* handle, int64_t window) {
#ifdef _WIN32
  auto* group = static_cast<Group*>(handle);
  if (group == nullptr) return 0;
  if (group->grabber) group->grabber->Stop();
  if (group->native_camera) group->native_camera->Stop();
  group->capturer->setState(tgcalls::VideoState::Active);
  group->grabber = std::make_unique<cloudora_group::WinScreenGrabber>(
      group->capturer, static_cast<intptr_t>(window));
  group->grabber->Start();
  return 1;
#else
  (void)handle;
  (void)window;
  return 0;
#endif
}

// Windows only: capture the camera with Media Foundation. Returns 1 when a
// camera was opened.
int32_t cg_camera_grab_start(void* handle) {
#ifdef _WIN32
  auto* group = static_cast<Group*>(handle);
  if (group == nullptr) return 0;
  if (group->native_camera) group->native_camera->Stop();
  if (group->grabber) group->grabber->Stop();
  group->capturer->setState(tgcalls::VideoState::Active);
  auto capturer = group->capturer;
  group->native_camera = std::make_unique<cloudora_camera::WinCamera>(
      [capturer](const uint8_t* data, int stride, int w, int h) {
        capturer->PushRgba(data, stride, w & ~1, h & ~1, 0);
      });
  if (!group->native_camera->Start()) {
    group->native_camera.reset();
    return 0;
  }
  return 1;
#else
  (void)handle;
  return 0;
#endif
}

// Windows only: newest self-view picture (BGRA). 1 when [out] was filled.
int32_t cg_camera_preview(void* handle, uint8_t* out, int32_t capacity, int32_t* width,
                          int32_t* height) {
#ifdef _WIN32
  auto* group = static_cast<Group*>(handle);
  if (group == nullptr || !group->native_camera || out == nullptr) return 0;
  int w = 0, h = 0;
  if (!group->native_camera->Preview(out, capacity, &w, &h)) return 0;
  *width = w;
  *height = h;
  return 1;
#else
  (void)handle; (void)out; (void)capacity; (void)width; (void)height;
  return 0;
#endif
}

void cg_camera_grab_stop(void* handle) {
#ifdef _WIN32
  auto* group = static_cast<Group*>(handle);
  if (group == nullptr) return;
  if (group->native_camera) group->native_camera->Stop();
  group->native_camera.reset();
#else
  (void)handle;
#endif
}

void cg_screen_grab_stop(void* handle) {
#ifdef _WIN32
  auto* group = static_cast<Group*>(handle);
  if (group == nullptr) return;
  if (group->grabber) group->grabber->Stop();
  group->grabber.reset();
#else
  (void)handle;
#endif
}

// Windows only: JSON list of shareable windows, written into out.
int32_t cg_window_list(char* out, int32_t capacity) {
#ifdef _WIN32
  if (out == nullptr || capacity <= 2) return 0;
  const std::string json = cloudora_group::ListWindows();
  const size_t n = std::min(json.size(), static_cast<size_t>(capacity) - 1);
  std::memcpy(out, json.data(), n);
  out[n] = '\0';
  return static_cast<int32_t>(n);
#else
  (void)out;
  (void)capacity;
  return 0;
#endif
}

// Remote video: JSON array of
// {"endpoint":"..","audio":ssrc,"quality":0..2,"groups":[{"semantics":"SIM","ssrcs":[..]}]}.
// Frames of listed endpoints arrive through the frame callback.
void cg_set_video_channels(void* handle, const char* json) {
  auto* group = static_cast<Group*>(handle);
  if (group == nullptr || !group->instance || json == nullptr) return;
  std::string parse_error;
  const json11::Json list = json11::Json::parse(json, parse_error);
  if (!parse_error.empty() || !list.is_array()) return;
  std::vector<tgcalls::VideoChannelDescription> channels;
  for (const auto& item : list.array_items()) {
    tgcalls::VideoChannelDescription d;
    d.endpointId = item["endpoint"].string_value();
    if (d.endpointId.empty()) continue;
    d.audioSsrc = static_cast<uint32_t>(item["audio"].number_value());
    d.userId = static_cast<int64_t>(d.audioSsrc);
    const int q = item["quality"].int_value();
    d.minQuality = d.maxQuality = q >= 2   ? tgcalls::VideoChannelDescription::Quality::Full
                                 : q == 1 ? tgcalls::VideoChannelDescription::Quality::Medium
                                          : tgcalls::VideoChannelDescription::Quality::Thumbnail;
    for (const auto& g : item["groups"].array_items()) {
      tgcalls::MediaSsrcGroup group_desc;
      group_desc.semantics = g["semantics"].string_value();
      for (const auto& s : g["ssrcs"].array_items()) {
        group_desc.ssrcs.push_back(static_cast<uint32_t>(s.number_value()));
      }
      d.ssrcGroups.push_back(std::move(group_desc));
    }
    {
      std::lock_guard<std::mutex> lock(group->sinks_mutex);
      if (group->sinks.find(d.endpointId) == group->sinks.end()) {
        auto* raw = group;
        auto sink = std::make_shared<cloudora_group::RgbaSink>(
            d.endpointId, group->sinks_alive,
            [raw](const std::string& endpoint, int w, int h, uint8_t* rgba) {
              const auto cb = raw->on_frame.load();
              if (cb == nullptr) {
                std::free(rgba);
                return;
              }
              // The receiver is asynchronous (Dart listener): give it its own copy.
              auto* name = static_cast<char*>(std::malloc(endpoint.size() + 1));
              if (name == nullptr) {
                std::free(rgba);
                return;
              }
              std::memcpy(name, endpoint.c_str(), endpoint.size() + 1);
              cb(raw->user, name, w, h, rgba);
            });
        group->sinks[d.endpointId] = sink;
        group->instance->addIncomingVideoOutput(d.endpointId, sink);
      }
    }
    channels.push_back(std::move(d));
  }
  group->instance->setRequestedVideoChannels(std::move(channels));
}

void cg_emit_join(void* handle, cg_join_cb on_join) {
  auto* group = static_cast<Group*>(handle);
  if (group == nullptr || !group->instance || on_join == nullptr) return;
  const auto shared = group->shared;
  group->instance->emitJoinPayload([=](const tgcalls::GroupJoinPayload& payload) {
    if (!shared->alive.load() || payload.json.empty()) return;
    auto* copy = static_cast<uint8_t*>(std::malloc(payload.json.size()));
    if (copy == nullptr) return;
    std::memcpy(copy, payload.json.data(), payload.json.size());
    on_join(0, payload.audioSsrc, copy, static_cast<int32_t>(payload.json.size()));
  });
}

void cg_set_join_response(void* handle, const char* json) {
  auto* group = static_cast<Group*>(handle);
  if (group == nullptr || !group->instance || json == nullptr) return;
  group->instance->setJoinResponsePayload(std::string(json));
}

void cg_set_muted(void* handle, int32_t muted) {
  auto* group = static_cast<Group*>(handle);
  if (group != nullptr && group->instance) group->instance->setIsMuted(muted != 0);
}

void cg_remove_ssrc(void* handle, uint32_t ssrc) {
  auto* group = static_cast<Group*>(handle);
  if (group != nullptr && group->instance) group->instance->removeSsrcs({ssrc});
}

void cg_set_volume(void* handle, uint32_t ssrc, double volume) {
  auto* group = static_cast<Group*>(handle);
  if (group != nullptr && group->instance) group->instance->setVolume(ssrc, volume);
}

void cg_stop(void* handle) {
  auto* group = static_cast<Group*>(handle);
  if (group == nullptr) return;
  group->shared->alive.store(false);
  group->sinks_alive->store(false);
  group->on_frame.store(nullptr);
#ifdef _WIN32
  if (group->grabber) group->grabber->Stop();
  if (group->native_camera) group->native_camera->Stop();
  if (group->loopback) group->loopback->Stop();
#endif
  group->capturer->setState(tgcalls::VideoState::Inactive);
  if (group->instance) {
    std::promise<void> done;
    auto future = done.get_future();
    group->instance->stop([&done]() { done.set_value(); });
    future.wait();
    group->instance.reset();
  }
#ifdef __ANDROID__
  cloudora::StopAAudio(group->audio.io.get());
#endif
  delete group;
}

}  // extern "C"
