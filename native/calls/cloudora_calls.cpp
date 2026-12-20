#include "cloudora_calls.h"

#ifdef _WIN32
#include "camera_win.h"
#endif

#ifdef __ANDROID__
#include <android/log.h>
#endif

#include <algorithm>
#include <array>
#include <atomic>
#include <cstdlib>
#include <cstring>
#include <future>
#include <memory>
#include <string>
#include <vector>

#include <chrono>
#include <mutex>

#include "Instance.h"
#include "VideoCaptureInterface.h"
#include "api/video/i420_buffer.h"
#include "api/video/video_frame.h"
#include "api/video/video_sink_interface.h"
#include "libyuv/convert.h"
#include "libyuv/convert_argb.h"
#include "libyuv/rotate.h"
#include "libyuv/scale.h"
#include "third-party/json11.hpp"
#ifdef __ANDROID__
#include "FakeAudioDeviceModule.h"
#include "aaudio_audio.h"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, "cloudora_calls", __VA_ARGS__)
#else
#include "modules/audio_device/include/audio_device.h"
#define LOGI(...) ((void)0)
#endif

namespace {

// State the engine's callback threads share with the Dart side.
struct Shared {
  std::atomic<bool> alive{true};
  std::atomic<cc_video_cb> on_frame{nullptr};
  std::atomic<cc_media_cb> on_media{nullptr};
  int64_t user = 0;
};

// Receives the other side's decoded frames, converts them to RGBA (at most
// ~640 px wide, ~20 per second) and hands them to Dart.
class RemoteSink : public rtc::VideoSinkInterface<webrtc::VideoFrame> {
 public:
  explicit RemoteSink(std::shared_ptr<Shared> shared) : shared_(std::move(shared)) {}

  void OnFrame(const webrtc::VideoFrame& frame) override {
    const auto cb = shared_->on_frame.load();
    if (!shared_->alive.load() || cb == nullptr) return;
    const auto now = std::chrono::steady_clock::now();
    if (now - last_ < std::chrono::milliseconds(45)) return;
    last_ = now;

    auto src = frame.video_frame_buffer()->ToI420();
    if (!src) return;
    int w = src->width();
    int h = src->height();
    const int turn = static_cast<int>(frame.rotation());

    auto rotated = webrtc::I420Buffer::Create(turn == 90 || turn == 270 ? h : w,
                                              turn == 90 || turn == 270 ? w : h);
    if (turn == 0) {
      libyuv::I420Copy(src->DataY(), src->StrideY(), src->DataU(), src->StrideU(), src->DataV(),
                       src->StrideV(), rotated->MutableDataY(), rotated->StrideY(),
                       rotated->MutableDataU(), rotated->StrideU(), rotated->MutableDataV(),
                       rotated->StrideV(), w, h);
    } else {
      const auto mode = turn == 90    ? libyuv::kRotate90
                        : turn == 180 ? libyuv::kRotate180
                                      : libyuv::kRotate270;
      libyuv::I420Rotate(src->DataY(), src->StrideY(), src->DataU(), src->StrideU(), src->DataV(),
                         src->StrideV(), rotated->MutableDataY(), rotated->StrideY(),
                         rotated->MutableDataU(), rotated->StrideU(), rotated->MutableDataV(),
                         rotated->StrideV(), w, h, mode);
    }
    w = rotated->width();
    h = rotated->height();

    auto out = rotated;
    if (w > 800) {
      const int nw = (w / 2) & ~1;
      const int nh = (h / 2) & ~1;
      auto scaled = webrtc::I420Buffer::Create(nw, nh);
      libyuv::I420Scale(rotated->DataY(), rotated->StrideY(), rotated->DataU(), rotated->StrideU(),
                        rotated->DataV(), rotated->StrideV(), w, h, scaled->MutableDataY(),
                        scaled->StrideY(), scaled->MutableDataU(), scaled->StrideU(),
                        scaled->MutableDataV(), scaled->StrideV(), nw, nh, libyuv::kFilterBilinear);
      out = scaled;
      w = nw;
      h = nh;
    }
    auto* rgba = static_cast<uint8_t*>(std::malloc(static_cast<size_t>(w) * h * 4));
    if (rgba == nullptr) return;
    libyuv::I420ToABGR(out->DataY(), out->StrideY(), out->DataU(), out->StrideU(), out->DataV(),
                       out->StrideV(), rgba, w * 4, w, h);
    cb(shared_->user, w, h, rgba);
  }

 private:
  std::shared_ptr<Shared> shared_;
  std::chrono::steady_clock::time_point last_{};
};

// The camera: Dart pushes frames, tgcalls pulls them through the sink.
class PushCapturer : public tgcalls::VideoCaptureInterface {
 public:
  void switchToDevice(std::string, bool) override {}
  void setState(tgcalls::VideoState state) override { state_ = state; }
  void setPreferredAspectRatio(float) override {}
  void setOutput(std::shared_ptr<rtc::VideoSinkInterface<webrtc::VideoFrame>> sink) override {
    std::lock_guard<std::mutex> lock(mutex_);
    sink_ = std::move(sink);
  }

  void Push(const uint8_t* y, int ys, const uint8_t* u, int us, const uint8_t* v, int vs,
            int uv_pixel, int w, int h, int rotation) {
    if (state_ != tgcalls::VideoState::Active) return;
    std::shared_ptr<rtc::VideoSinkInterface<webrtc::VideoFrame>> sink;
    {
      std::lock_guard<std::mutex> lock(mutex_);
      sink = sink_;
    }
    if (!sink || w <= 0 || h <= 0) return;
    auto buffer = webrtc::I420Buffer::Create(w, h);
    libyuv::Android420ToI420(y, ys, u, us, v, vs, uv_pixel, buffer->MutableDataY(),
                             buffer->StrideY(), buffer->MutableDataU(), buffer->StrideU(),
                             buffer->MutableDataV(), buffer->StrideV(), w, h);
    const auto stamp = std::chrono::duration_cast<std::chrono::microseconds>(
                           std::chrono::steady_clock::now().time_since_epoch())
                           .count();
    auto frame = webrtc::VideoFrame::Builder()
                     .set_video_frame_buffer(buffer)
                     .set_rotation(static_cast<webrtc::VideoRotation>(rotation))
                     .set_timestamp_us(stamp)
                     .build();
    sink->OnFrame(frame);
  }

  // Bytes B,G,R,A (Windows Media Foundation camera).
  void PushBgra(const uint8_t* data, int stride, int w, int h) {
    if (state_ != tgcalls::VideoState::Active || data == nullptr || w <= 0 || h <= 0) return;
    std::shared_ptr<rtc::VideoSinkInterface<webrtc::VideoFrame>> sink;
    {
      std::lock_guard<std::mutex> lock(mutex_);
      sink = sink_;
    }
    if (!sink) return;
    auto buffer = webrtc::I420Buffer::Create(w, h);
    libyuv::ARGBToI420(data, stride, buffer->MutableDataY(), buffer->StrideY(),
                       buffer->MutableDataU(), buffer->StrideU(), buffer->MutableDataV(),
                       buffer->StrideV(), w, h);
    const auto stamp = std::chrono::duration_cast<std::chrono::microseconds>(
                           std::chrono::steady_clock::now().time_since_epoch())
                           .count();
    auto frame = webrtc::VideoFrame::Builder()
                     .set_video_frame_buffer(buffer)
                     .set_rotation(webrtc::kVideoRotation_0)
                     .set_timestamp_us(stamp)
                     .build();
    sink->OnFrame(frame);
  }

 private:
  std::mutex mutex_;
  std::shared_ptr<rtc::VideoSinkInterface<webrtc::VideoFrame>> sink_;
  std::atomic<tgcalls::VideoState> state_{tgcalls::VideoState::Inactive};
};

struct Call {
  std::unique_ptr<tgcalls::Instance> instance;
#ifdef __ANDROID__
  cloudora::AudioPair audio;
#endif
  std::shared_ptr<Shared> shared = std::make_shared<Shared>();
  std::shared_ptr<PushCapturer> capturer = std::make_shared<PushCapturer>();
  std::shared_ptr<RemoteSink> remote;
#ifdef _WIN32
  std::unique_ptr<cloudora_camera::WinCamera> native_camera;
#endif
};

void CopyError(char* out, int32_t capacity, const std::string& text) {
  if (out == nullptr || capacity <= 0) return;
  std::strncpy(out, text.c_str(), static_cast<size_t>(capacity) - 1);
  out[capacity - 1] = '\0';
}

std::vector<uint8_t> FromBase64(const std::string& text) {
  static const std::string kChars =
      "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  std::vector<uint8_t> out;
  int value = 0;
  int bits = -8;
  for (unsigned char c : text) {
    if (c == '=') break;
    size_t pos = kChars.find(static_cast<char>(c));
    if (pos == std::string::npos) continue;  // ignore whitespace / url-safe leftovers
    value = (value << 6) + static_cast<int>(pos);
    bits += 6;
    if (bits >= 0) {
      out.push_back(static_cast<uint8_t>((value >> bits) & 0xFF));
      bits -= 8;
    }
  }
  return out;
}

}  // namespace

extern "C" {

int32_t cc_max_layer(void) { return tgcalls::Meta::MaxLayer(); }

int32_t cc_versions(char* out, int32_t capacity) {
  std::string joined;
  for (const auto& v : tgcalls::Meta::Versions()) {
    if (!joined.empty()) joined += ",";
    joined += v;
  }
  CopyError(out, capacity, joined);
  return static_cast<int32_t>(joined.size());
}

void* cc_start(const char* config_json, cc_state_cb on_state, cc_signal_cb on_signal,
               int64_t user, char* error, int32_t error_capacity) {
  if (config_json == nullptr) {
    CopyError(error, error_capacity, "no configuration");
    return nullptr;
  }
  std::string parse_error;
  const json11::Json cfg = json11::Json::parse(config_json, parse_error);
  if (!parse_error.empty() || !cfg.is_object()) {
    CopyError(error, error_capacity, "bad configuration: " + parse_error);
    return nullptr;
  }

  const std::vector<uint8_t> key_bytes = FromBase64(cfg["key"].string_value());
  if (key_bytes.size() != tgcalls::EncryptionKey::kSize) {
    CopyError(error, error_capacity, "encryption key must be 256 bytes");
    return nullptr;
  }
  auto key = std::make_shared<std::array<uint8_t, tgcalls::EncryptionKey::kSize>>();
  std::memcpy(key->data(), key_bytes.data(), key->size());

  const std::string version = cfg["version"].string_value();
  bool known = false;
  for (const auto& v : tgcalls::Meta::Versions()) known = known || v == version;
  if (!known) {
    CopyError(error, error_capacity, "unsupported protocol version " + version);
    return nullptr;
  }

  auto call = std::make_unique<Call>();
#ifdef __ANDROID__
  call->audio = cloudora::CreateAAudioPair();
#endif
  const auto shared = call->shared;
  shared->user = user;
  const bool with_video = cfg["video"].bool_value();

  tgcalls::Descriptor descriptor{
      .version = version,
      .encryptionKey = tgcalls::EncryptionKey(key, cfg["outgoing"].bool_value()),
  };
  descriptor.config.initializationTimeout =
      cfg["initTimeout"].is_number() ? cfg["initTimeout"].number_value() : 30.0;
  descriptor.config.receiveTimeout =
      cfg["receiveTimeout"].is_number() ? cfg["receiveTimeout"].number_value() : 20.0;
  descriptor.config.dataSaving = tgcalls::DataSaving::Never;
  descriptor.config.enableP2P = cfg["allowP2p"].bool_value();
  descriptor.config.allowTCP = false;
  descriptor.config.enableAEC = true;
  descriptor.config.enableNS = true;
  descriptor.config.enableAGC = true;
  descriptor.config.enableVolumeControl = false;
  descriptor.config.maxApiLayer = static_cast<int>(cfg["maxLayer"].int_value());
  descriptor.config.customParameters = cfg["customParameters"].string_value();
  descriptor.initialNetworkType = tgcalls::NetworkType::Unknown;

  for (const auto& e : cfg["endpoints"].array_items()) {
    tgcalls::Endpoint endpoint;
    endpoint.endpointId = static_cast<int64_t>(e["id"].number_value());
    endpoint.host.ipv4 = e["ipv4"].string_value();
    endpoint.host.ipv6 = e["ipv6"].string_value();
    endpoint.port = static_cast<uint16_t>(e["port"].int_value());
    endpoint.type = tgcalls::EndpointType::UdpRelay;
    const auto tag = FromBase64(e["peerTag"].string_value());
    std::memcpy(endpoint.peerTag, tag.data(), std::min<size_t>(tag.size(), 16));
    descriptor.endpoints.push_back(endpoint);
  }
  for (const auto& s : cfg["rtcServers"].array_items()) {
    tgcalls::RtcServer server;
    server.id = static_cast<uint8_t>(s["id"].int_value());
    server.host = s["host"].string_value();
    server.port = static_cast<uint16_t>(s["port"].int_value());
    server.login = s["login"].string_value();
    server.password = s["password"].string_value();
    server.isTurn = s["turn"].bool_value();
    descriptor.rtcServers.push_back(server);
  }

  descriptor.stateUpdated = [=](tgcalls::State state) {
    if (shared->alive.load() && on_state) on_state(user, static_cast<int32_t>(state));
  };
  descriptor.remoteMediaStateUpdated = [=](tgcalls::AudioState audio, tgcalls::VideoState video) {
    const auto cb = shared->on_media.load();
    if (shared->alive.load() && cb) {
      cb(user, audio == tgcalls::AudioState::Active ? 1 : 0, static_cast<int32_t>(video));
    }
  };
  if (with_video) {
    call->capturer->setState(tgcalls::VideoState::Active);
    descriptor.videoCapture = call->capturer;
  }
  descriptor.signalingDataEmitted = [=](const std::vector<uint8_t>& data) {
    if (!shared->alive.load() || !on_signal || data.empty()) return;
    auto* copy = static_cast<uint8_t*>(std::malloc(data.size()));
    if (copy == nullptr) return;
    std::memcpy(copy, data.data(), data.size());
    on_signal(user, copy, static_cast<int32_t>(data.size()));
  };

#ifdef __ANDROID__
  tgcalls::FakeAudioDeviceModule::Options options;
  options.samples_per_sec = cloudora::kSampleRate;
  options.num_channels = cloudora::kChannels;
  descriptor.createAudioDeviceModule =
      tgcalls::FakeAudioDeviceModule::Creator(call->audio.renderer, call->audio.recorder, options);
#else
  // Windows: WebRTC's own device module (WASAPI).
  descriptor.createAudioDeviceModule = [](webrtc::TaskQueueFactory* factory) {
    return webrtc::AudioDeviceModule::Create(webrtc::AudioDeviceModule::kPlatformDefaultAudio,
                                             factory);
  };
#endif

  call->instance = tgcalls::Meta::Create(version, std::move(descriptor));
  if (!call->instance) {
    CopyError(error, error_capacity, "the call engine could not be created");
    return nullptr;
  }
  call->instance->setNetworkType(tgcalls::NetworkType::Unknown);
  call->instance->setMuteMicrophone(false);
  if (call->instance->supportsVideo()) {
    call->remote = std::make_shared<RemoteSink>(shared);
    call->instance->setIncomingVideoOutput(call->remote);
  }
  LOGI("call started, protocol %s", version.c_str());
  return call.release();
}

void cc_signal_in(void* handle, const uint8_t* data, int32_t length) {
  auto* call = static_cast<Call*>(handle);
  if (call == nullptr || call->instance == nullptr || data == nullptr || length <= 0) return;
  call->instance->receiveSignalingData(std::vector<uint8_t>(data, data + length));
}

void cc_set_mute(void* handle, int32_t muted) {
  auto* call = static_cast<Call*>(handle);
  if (call != nullptr && call->instance) call->instance->setMuteMicrophone(muted != 0);
}

void cc_free(void* pointer) { std::free(pointer); }

void cc_set_video_callbacks(void* handle, cc_video_cb on_frame, cc_media_cb on_media) {
  auto* call = static_cast<Call*>(handle);
  if (call == nullptr) return;
  call->shared->on_frame.store(on_frame);
  call->shared->on_media.store(on_media);
}

void cc_video_enable(void* handle, int32_t enabled) {
  auto* call = static_cast<Call*>(handle);
  if (call == nullptr || !call->instance || !call->instance->supportsVideo()) return;
  if (enabled != 0) {
    call->capturer->setState(tgcalls::VideoState::Active);
    call->instance->setVideoCapture(call->capturer);
  } else {
    call->capturer->setState(tgcalls::VideoState::Inactive);
    call->instance->setVideoCapture(nullptr);
  }
}

void cc_video_push(void* handle, const uint8_t* y, int32_t y_stride, const uint8_t* u,
                   int32_t u_stride, const uint8_t* v, int32_t v_stride, int32_t uv_pixel_stride,
                   int32_t width, int32_t height, int32_t rotation) {
  auto* call = static_cast<Call*>(handle);
  if (call == nullptr || !call->shared->alive.load() || y == nullptr || u == nullptr ||
      v == nullptr) {
    return;
  }
  call->capturer->Push(y, y_stride, u, u_stride, v, v_stride, uv_pixel_stride, width, height,
                       rotation);
}

// Windows: capture the camera natively (Media Foundation). 1 when opened.
int32_t cc_video_grab_start(void* handle) {
#ifdef _WIN32
  auto* call = static_cast<Call*>(handle);
  if (call == nullptr || !call->instance || !call->instance->supportsVideo()) return 0;
  if (call->native_camera) call->native_camera->Stop();
  auto capturer = call->capturer;
  call->native_camera = std::make_unique<cloudora_camera::WinCamera>(
      [capturer](const uint8_t* data, int stride, int w, int h) {
        capturer->PushBgra(data, stride, w & ~1, h & ~1);
      });
  if (!call->native_camera->Start()) {
    call->native_camera.reset();
    return 0;
  }
  call->capturer->setState(tgcalls::VideoState::Active);
  call->instance->setVideoCapture(call->capturer);
  return 1;
#else
  (void)handle;
  return 0;
#endif
}

int32_t cc_video_preview(void* handle, uint8_t* out, int32_t capacity, int32_t* width,
                         int32_t* height) {
#ifdef _WIN32
  auto* call = static_cast<Call*>(handle);
  if (call == nullptr || !call->native_camera || out == nullptr) return 0;
  int w = 0, h = 0;
  if (!call->native_camera->Preview(out, capacity, &w, &h)) return 0;
  *width = w;
  *height = h;
  return 1;
#else
  (void)handle; (void)out; (void)capacity; (void)width; (void)height;
  return 0;
#endif
}

void cc_video_grab_stop(void* handle) {
#ifdef _WIN32
  auto* call = static_cast<Call*>(handle);
  if (call == nullptr) return;
  if (call->native_camera) call->native_camera->Stop();
  call->native_camera.reset();
  if (call->instance && call->instance->supportsVideo()) {
    call->capturer->setState(tgcalls::VideoState::Inactive);
    call->instance->setVideoCapture(nullptr);
  }
#else
  (void)handle;
#endif
}

void cc_stop(void* handle) {
  auto* call = static_cast<Call*>(handle);
  if (call == nullptr) return;
#ifdef _WIN32
  if (call->native_camera) call->native_camera->Stop();
#endif
  call->shared->alive.store(false);
  if (call->instance) {
    std::promise<void> done;
    auto future = done.get_future();
    call->instance->stop([&done](tgcalls::FinalState) { done.set_value(); });
    future.wait();
    call->instance.reset();
  }
#ifdef __ANDROID__
  cloudora::StopAAudio(call->audio.io.get());
#endif
  delete call;
}

}  // extern "C"
