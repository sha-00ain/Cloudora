// Windows system-audio capture (WASAPI loopback of the default output device).
// Feeds 10 ms frames (48 kHz, mono, 16-bit) to tgcalls' FakeAudioDeviceModule
// as its "microphone", so a screen-share instance can carry the computer's
// sound. Silence is delivered whenever nothing is playing.
#ifndef CLOUDORA_LOOPBACK_WIN_H
#define CLOUDORA_LOOPBACK_WIN_H
#ifdef _WIN32

#include <windows.h>

#include <audioclient.h>
#include <mmdeviceapi.h>

#include <atomic>
#include <chrono>
#include <cstdint>
#include <deque>
#include <memory>
#include <mutex>
#include <thread>
#include <vector>

#include "FakeAudioDeviceModule.h"

namespace cloudora_loopback {

constexpr int kRate = 48000;
constexpr int kFrame = 480;  // 10 ms

class Loopback {
 public:
  ~Loopback() { Stop(); }

  void Start() {
    if (running_.exchange(true)) return;
    thread_ = std::thread([this] { Loop(); });
  }

  void Stop() {
    if (!running_.exchange(false)) return;
    if (thread_.joinable()) thread_.join();
  }

  // Fills 480 samples; missing samples are silence.
  void Take(int16_t* out) {
    std::lock_guard<std::mutex> lock(mutex_);
    for (int i = 0; i < kFrame; ++i) {
      if (ring_.empty()) {
        out[i] = 0;
      } else {
        out[i] = ring_.front();
        ring_.pop_front();
      }
    }
  }

 private:
  template <class T>
  static void Release(T*& p) {
    if (p != nullptr) {
      p->Release();
      p = nullptr;
    }
  }

  void Put(const std::vector<int16_t>& samples) {
    std::lock_guard<std::mutex> lock(mutex_);
    for (auto s : samples) ring_.push_back(s);
    while (ring_.size() > 9600) ring_.pop_front();  // keep latency under 200 ms
  }

  void Loop() {
    const bool com = SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED));
    IMMDeviceEnumerator* enumerator = nullptr;
    IMMDevice* device = nullptr;
    IAudioClient* client = nullptr;
    IAudioCaptureClient* capture = nullptr;
    WAVEFORMATEX* format = nullptr;
    bool started = false;
    if (SUCCEEDED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                   __uuidof(IMMDeviceEnumerator),
                                   reinterpret_cast<void**>(&enumerator))) &&
        SUCCEEDED(enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device)) &&
        SUCCEEDED(device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                                   reinterpret_cast<void**>(&client))) &&
        SUCCEEDED(client->GetMixFormat(&format)) &&
        SUCCEEDED(client->Initialize(AUDCLNT_SHAREMODE_SHARED, AUDCLNT_STREAMFLAGS_LOOPBACK,
                                     2000000, 0, format, nullptr)) &&
        SUCCEEDED(client->GetService(__uuidof(IAudioCaptureClient),
                                     reinterpret_cast<void**>(&capture))) &&
        SUCCEEDED(client->Start())) {
      started = true;
    }
    if (started) {
      const int channels = format->nChannels > 0 ? format->nChannels : 1;
      const int rate = format->nSamplesPerSec > 0 ? static_cast<int>(format->nSamplesPerSec) : kRate;
      const bool is_float = format->wBitsPerSample == 32;
      const double step = static_cast<double>(rate) / kRate;
      double position = 0;
      std::vector<float> mono;
      std::vector<int16_t> out;
      while (running_.load()) {
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
        UINT32 packet = 0;
        while (running_.load() && SUCCEEDED(capture->GetNextPacketSize(&packet)) && packet > 0) {
          BYTE* data = nullptr;
          UINT32 frames = 0;
          DWORD flags = 0;
          if (FAILED(capture->GetBuffer(&data, &frames, &flags, nullptr, nullptr))) break;
          mono.assign(frames, 0.0f);
          if ((flags & AUDCLNT_BUFFERFLAGS_SILENT) == 0 && data != nullptr) {
            for (UINT32 f = 0; f < frames; ++f) {
              float sum = 0;
              for (int c = 0; c < channels; ++c) {
                const size_t idx = static_cast<size_t>(f) * channels + c;
                sum += is_float ? reinterpret_cast<const float*>(data)[idx]
                                : reinterpret_cast<const int16_t*>(data)[idx] / 32768.0f;
              }
              mono[f] = sum / channels;
            }
          }
          capture->ReleaseBuffer(frames);
          // Linear resample to 48 kHz.
          out.clear();
          while (position + 1 < static_cast<double>(frames)) {
            const size_t i = static_cast<size_t>(position);
            const float frac = static_cast<float>(position - static_cast<double>(i));
            float v = mono[i] * (1 - frac) + mono[i + 1] * frac;
            if (v > 1.0f) v = 1.0f;
            if (v < -1.0f) v = -1.0f;
            out.push_back(static_cast<int16_t>(v * 32767.0f));
            position += step;
          }
          position -= static_cast<double>(frames);
          if (position < 0) position = 0;
          Put(out);
        }
      }
      client->Stop();
    }
    if (format != nullptr) CoTaskMemFree(format);
    Release(capture);
    Release(client);
    Release(device);
    Release(enumerator);
    if (com) CoUninitialize();
  }

  std::mutex mutex_;
  std::deque<int16_t> ring_;
  std::atomic<bool> running_{false};
  std::thread thread_;
};

class Recorder : public tgcalls::FakeAudioDeviceModule::Recorder {
 public:
  explicit Recorder(std::shared_ptr<Loopback> loopback)
      : loopback_(std::move(loopback)), buffer_(kFrame) {}
  tgcalls::AudioFrame Record() override {
    loopback_->Take(buffer_.data());
    tgcalls::AudioFrame frame;
    frame.audio_samples = buffer_.data();
    frame.num_samples = kFrame;
    frame.bytes_per_sample = 2;
    frame.num_channels = 1;
    frame.samples_per_sec = kRate;
    frame.elapsed_time_ms = 0;
    frame.ntp_time_ms = 0;
    return frame;
  }

 private:
  std::shared_ptr<Loopback> loopback_;
  std::vector<int16_t> buffer_;
};

// Plays nothing: the screen instance only sends.
class NullRenderer : public tgcalls::FakeAudioDeviceModule::Renderer {
 public:
  bool Render(const tgcalls::AudioFrame&) override { return true; }
};

}  // namespace cloudora_loopback

#endif  // _WIN32
#endif  // CLOUDORA_LOOPBACK_WIN_H
