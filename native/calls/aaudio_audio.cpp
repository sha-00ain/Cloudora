#include "aaudio_audio.h"

#include <dlfcn.h>

#include <aaudio/AAudio.h>
#include <android/log.h>

#include <algorithm>
#include <atomic>
#include <cstring>
#include <deque>
#include <mutex>
#include <vector>

#define LOGW(...) __android_log_print(ANDROID_LOG_WARN, "cloudora_calls", __VA_ARGS__)

namespace cloudora {
namespace {

constexpr size_t kFrame = kSampleRate / 100;          // 10 ms
constexpr size_t kMaxBuffered = kSampleRate;           // 1 s, drop the oldest

}  // namespace

class AAudioIo {
 public:
  ~AAudioIo() { Stop(); }

  // Called when tgcalls starts recording / playing.
  void StartCapture() {
    std::lock_guard<std::mutex> lock(mutex_);
    if (capture_ != nullptr) return;
    capture_ = Open(AAUDIO_DIRECTION_INPUT);
    Start(capture_);
  }
  void StartPlayout() {
    std::lock_guard<std::mutex> lock(mutex_);
    if (playout_ != nullptr) return;
    playout_ = Open(AAUDIO_DIRECTION_OUTPUT);
    Start(playout_);
  }

  void Stop() {
    AAudioStream* c = nullptr;
    AAudioStream* p = nullptr;
    {
      std::lock_guard<std::mutex> lock(mutex_);
      std::swap(c, capture_);
      std::swap(p, playout_);
    }
    // Closing outside the lock: stopping waits for the callbacks to finish.
    Close(c);
    Close(p);
  }

  // 10 ms of microphone samples; zeros if the phone has not delivered enough.
  void TakeCaptured(int16_t* out) {
    StartCapture();
    std::lock_guard<std::mutex> lock(ring_mutex_);
    size_t have = captured_.size();
    size_t n = std::min(have, kFrame);
    for (size_t i = 0; i < n; ++i) {
      out[i] = captured_.front();
      captured_.pop_front();
    }
    for (size_t i = n; i < kFrame; ++i) out[i] = 0;
  }

  void PutPlayout(const int16_t* samples, size_t count, size_t channels) {
    StartPlayout();
    std::lock_guard<std::mutex> lock(ring_mutex_);
    for (size_t i = 0; i < count; ++i) {
      int32_t v = samples[i * channels];
      if (channels == 2) v = (v + samples[i * channels + 1]) / 2;
      playout_ring_.push_back(static_cast<int16_t>(v));
    }
    while (playout_ring_.size() > kMaxBuffered) playout_ring_.pop_front();
  }

 private:
  static aaudio_data_callback_result_t OnCapture(AAudioStream*, void* user, void* data,
                                                 int32_t frames) {
    auto* self = static_cast<AAudioIo*>(user);
    const auto* in = static_cast<const int16_t*>(data);
    std::lock_guard<std::mutex> lock(self->ring_mutex_);
    for (int32_t i = 0; i < frames; ++i) self->captured_.push_back(in[i]);
    while (self->captured_.size() > kMaxBuffered) self->captured_.pop_front();
    return AAUDIO_CALLBACK_RESULT_CONTINUE;
  }

  static aaudio_data_callback_result_t OnPlayout(AAudioStream*, void* user, void* data,
                                                 int32_t frames) {
    auto* self = static_cast<AAudioIo*>(user);
    auto* out = static_cast<int16_t*>(data);
    std::lock_guard<std::mutex> lock(self->ring_mutex_);
    for (int32_t i = 0; i < frames; ++i) {
      if (self->playout_ring_.empty()) {
        out[i] = 0;
      } else {
        out[i] = self->playout_ring_.front();
        self->playout_ring_.pop_front();
      }
    }
    return AAUDIO_CALLBACK_RESULT_CONTINUE;
  }

  AAudioStream* Open(aaudio_direction_t direction) {
    AAudioStreamBuilder* builder = nullptr;
    if (AAudio_createStreamBuilder(&builder) != AAUDIO_OK) return nullptr;
    AAudioStreamBuilder_setDirection(builder, direction);
    AAudioStreamBuilder_setSampleRate(builder, kSampleRate);
    AAudioStreamBuilder_setChannelCount(builder, kChannels);
    AAudioStreamBuilder_setFormat(builder, AAUDIO_FORMAT_PCM_I16);
    AAudioStreamBuilder_setSharingMode(builder, AAUDIO_SHARING_MODE_SHARED);
    AAudioStreamBuilder_setPerformanceMode(builder, AAUDIO_PERFORMANCE_MODE_LOW_LATENCY);
    // These setters exist from Android 9 (API 28); the build targets API 26,
    // so they are looked up at run time and skipped where missing.
    if (direction == AAUDIO_DIRECTION_INPUT) {
      using SetPreset = void (*)(AAudioStreamBuilder*, aaudio_input_preset_t);
      auto f = reinterpret_cast<SetPreset>(dlsym(RTLD_DEFAULT, "AAudioStreamBuilder_setInputPreset"));
      // Lets the phone apply its own echo cancellation where it has one.
      if (f != nullptr) f(builder, AAUDIO_INPUT_PRESET_VOICE_COMMUNICATION);
    } else {
      using SetUsage = void (*)(AAudioStreamBuilder*, aaudio_usage_t);
      using SetType = void (*)(AAudioStreamBuilder*, aaudio_content_type_t);
      auto u = reinterpret_cast<SetUsage>(dlsym(RTLD_DEFAULT, "AAudioStreamBuilder_setUsage"));
      auto t = reinterpret_cast<SetType>(dlsym(RTLD_DEFAULT, "AAudioStreamBuilder_setContentType"));
      if (u != nullptr) u(builder, AAUDIO_USAGE_VOICE_COMMUNICATION);
      if (t != nullptr) t(builder, AAUDIO_CONTENT_TYPE_SPEECH);
    }
    AAudioStreamBuilder_setDataCallback(
        builder, direction == AAUDIO_DIRECTION_INPUT ? &OnCapture : &OnPlayout, this);
    AAudioStream* stream = nullptr;
    aaudio_result_t r = AAudioStreamBuilder_openStream(builder, &stream);
    AAudioStreamBuilder_delete(builder);
    if (r != AAUDIO_OK) {
      LOGW("AAudio open failed: %s", AAudio_convertResultToText(r));
      return nullptr;
    }
    return stream;
  }

  static void Start(AAudioStream* s) {
    if (s == nullptr) return;
    aaudio_result_t r = AAudioStream_requestStart(s);
    if (r != AAUDIO_OK) LOGW("AAudio start failed: %s", AAudio_convertResultToText(r));
  }

  static void Close(AAudioStream* s) {
    if (s == nullptr) return;
    AAudioStream_requestStop(s);
    AAudioStream_close(s);
  }

  std::mutex mutex_;
  AAudioStream* capture_ = nullptr;
  AAudioStream* playout_ = nullptr;
  std::mutex ring_mutex_;
  std::deque<int16_t> captured_;
  std::deque<int16_t> playout_ring_;
};

namespace {

class RendererImpl : public tgcalls::FakeAudioDeviceModule::Renderer {
 public:
  explicit RendererImpl(std::shared_ptr<AAudioIo> io) : io_(std::move(io)) {}
  bool Render(const tgcalls::AudioFrame& frame) override {
    io_->PutPlayout(frame.audio_samples, frame.num_samples, frame.num_channels);
    return true;
  }

 private:
  std::shared_ptr<AAudioIo> io_;
};

class RecorderImpl : public tgcalls::FakeAudioDeviceModule::Recorder {
 public:
  explicit RecorderImpl(std::shared_ptr<AAudioIo> io) : io_(std::move(io)), buffer_(kFrame) {}
  tgcalls::AudioFrame Record() override {
    io_->TakeCaptured(buffer_.data());
    tgcalls::AudioFrame frame;
    frame.audio_samples = buffer_.data();
    frame.num_samples = kFrame;
    frame.bytes_per_sample = 2 * kChannels;
    frame.num_channels = kChannels;
    frame.samples_per_sec = kSampleRate;
    frame.elapsed_time_ms = 0;
    frame.ntp_time_ms = 0;
    return frame;
  }

 private:
  std::shared_ptr<AAudioIo> io_;
  std::vector<int16_t> buffer_;
};

}  // namespace

AudioPair CreateAAudioPair() {
  auto io = std::make_shared<AAudioIo>();
  AudioPair pair;
  pair.io = io;
  pair.renderer = std::make_shared<RendererImpl>(io);
  pair.recorder = std::make_shared<RecorderImpl>(io);
  return pair;
}

void StopAAudio(AAudioIo* io) {
  if (io != nullptr) io->Stop();
}

}  // namespace cloudora
