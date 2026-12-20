// Windows camera capture through Media Foundation (the camera_windows plugin
// has no image stream). Runs on its own thread and hands BGRA frames to a
// callback; used for both 1:1 and group video calls.
#ifndef CLOUDORA_CAMERA_WIN_H
#define CLOUDORA_CAMERA_WIN_H
#ifdef _WIN32

#include <windows.h>

#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>

#include "libyuv/scale_argb.h"

#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstring>
#include <functional>
#include <mutex>
#include <thread>
#include <vector>

namespace cloudora_camera {

using FrameFn = std::function<void(const uint8_t* bgra, int stride, int w, int h)>;

class WinCamera {
 public:
  explicit WinCamera(FrameFn on_frame) : on_frame_(std::move(on_frame)) {}
  ~WinCamera() { Stop(); }

  // Returns false when no camera could be opened (checked synchronously).
  bool Start() {
    if (running_.exchange(true)) return true;
    ready_.store(0);
    thread_ = std::thread([this] { Loop(); });
    while (ready_.load() == 0) std::this_thread::sleep_for(std::chrono::milliseconds(5));
    if (ready_.load() == 2) {
      Stop();
      return false;
    }
    return true;
  }

  void Stop() {
    if (!running_.exchange(false)) return;
    if (thread_.joinable()) thread_.join();
  }

  // Latest self-view picture (BGRA, at most 320 px wide). Returns false when
  // there is no new picture since the last call or [capacity] is too small.
  bool Preview(uint8_t* out, int capacity, int* w, int* h) {
    std::lock_guard<std::mutex> lock(preview_mutex_);
    if (!preview_fresh_ || preview_.empty() || static_cast<int>(preview_.size()) > capacity) {
      return false;
    }
    std::memcpy(out, preview_.data(), preview_.size());
    *w = preview_w_;
    *h = preview_h_;
    preview_fresh_ = false;
    return true;
  }

 private:
  void UpdatePreview(const uint8_t* bgra, int stride, int w, int h) {
    const auto now = std::chrono::steady_clock::now();
    if (now - last_preview_ < std::chrono::milliseconds(80)) return;
    last_preview_ = now;
    const int tw = w > 320 ? 320 : w;
    const int th = (static_cast<int>(static_cast<long long>(h) * tw / w)) & ~1;
    if (tw <= 0 || th <= 0) return;
    std::lock_guard<std::mutex> lock(preview_mutex_);
    preview_.resize(static_cast<size_t>(tw) * th * 4);
    libyuv::ARGBScale(bgra, stride, w, h, preview_.data(), tw * 4, tw, th, libyuv::kFilterBilinear);
    preview_w_ = tw;
    preview_h_ = th;
    preview_fresh_ = true;
  }

  template <class T>
  static void Release(T*& p) {
    if (p != nullptr) {
      p->Release();
      p = nullptr;
    }
  }

  void Loop() {
    const bool com = SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED));
    const bool mf = SUCCEEDED(MFStartup(MF_VERSION));
    IMFAttributes* attrs = nullptr;
    IMFActivate** devices = nullptr;
    UINT32 count = 0;
    IMFMediaSource* source = nullptr;
    IMFSourceReader* reader = nullptr;
    if (mf && SUCCEEDED(MFCreateAttributes(&attrs, 2))) {
      attrs->SetGUID(MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE,
                     MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_GUID);
      if (SUCCEEDED(MFEnumDeviceSources(attrs, &devices, &count)) && count > 0) {
        devices[0]->ActivateObject(IID_PPV_ARGS(&source));
      }
    }
    if (source != nullptr) {
      IMFAttributes* ra = nullptr;
      if (SUCCEEDED(MFCreateAttributes(&ra, 1))) {
        ra->SetUINT32(MF_SOURCE_READER_ENABLE_VIDEO_PROCESSING, TRUE);
        MFCreateSourceReaderFromMediaSource(source, ra, &reader);
        Release(ra);
      }
    }
    int width = 0, height = 0;
    LONG stride = 0;
    if (reader != nullptr) {
      IMFMediaType* type = nullptr;
      if (SUCCEEDED(MFCreateMediaType(&type))) {
        type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
        type->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_RGB32);
        if (FAILED(reader->SetCurrentMediaType(MF_SOURCE_READER_FIRST_VIDEO_STREAM, nullptr,
                                               type))) {
          Release(reader);
        }
        Release(type);
      }
    }
    if (reader != nullptr) {
      IMFMediaType* cur = nullptr;
      if (SUCCEEDED(reader->GetCurrentMediaType(MF_SOURCE_READER_FIRST_VIDEO_STREAM, &cur))) {
        UINT32 w = 0, h = 0;
        MFGetAttributeSize(cur, MF_MT_FRAME_SIZE, &w, &h);
        width = static_cast<int>(w);
        height = static_cast<int>(h);
        UINT32 s = 0;
        if (SUCCEEDED(cur->GetUINT32(MF_MT_DEFAULT_STRIDE, &s))) {
          stride = static_cast<LONG>(static_cast<INT32>(s));
        } else {
          stride = width * 4;
        }
        Release(cur);
      }
    }
    if (reader == nullptr || width <= 0 || height <= 0) {
      ready_.store(2);
    } else {
      ready_.store(1);
      std::vector<uint8_t> flipped;
      while (running_.load()) {
        DWORD flags = 0;
        IMFSample* sample = nullptr;
        if (FAILED(reader->ReadSample(MF_SOURCE_READER_FIRST_VIDEO_STREAM, 0, nullptr, &flags,
                                      nullptr, &sample))) {
          break;
        }
        if ((flags & MF_SOURCE_READERF_ENDOFSTREAM) != 0) {
          Release(sample);
          break;
        }
        if (sample == nullptr) continue;
        IMFMediaBuffer* buffer = nullptr;
        if (SUCCEEDED(sample->ConvertToContiguousBuffer(&buffer))) {
          BYTE* data = nullptr;
          DWORD max = 0, len = 0;
          if (SUCCEEDED(buffer->Lock(&data, &max, &len))) {
            const int abs_stride = static_cast<int>(stride < 0 ? -stride : stride);
            if (len >= static_cast<DWORD>(abs_stride) * static_cast<DWORD>(height)) {
              if (stride < 0) {
                // Bottom-up image: flip rows so frames are top-down.
                flipped.resize(static_cast<size_t>(abs_stride) * height);
                for (int y = 0; y < height; ++y) {
                  std::memcpy(flipped.data() + static_cast<size_t>(y) * abs_stride,
                              data + static_cast<size_t>(height - 1 - y) * abs_stride,
                              static_cast<size_t>(abs_stride));
                }
                UpdatePreview(flipped.data(), abs_stride, width, height);
                on_frame_(flipped.data(), abs_stride, width, height);
              } else {
                UpdatePreview(data, abs_stride, width, height);
                on_frame_(data, abs_stride, width, height);
              }
            }
            buffer->Unlock();
          }
          Release(buffer);
        }
        Release(sample);
      }
    }
    Release(reader);
    if (source != nullptr) {
      source->Shutdown();
      Release(source);
    }
    if (devices != nullptr) {
      for (UINT32 i = 0; i < count; ++i) Release(devices[i]);
      CoTaskMemFree(devices);
    }
    Release(attrs);
    if (mf) MFShutdown();
    if (com) CoUninitialize();
    if (ready_.load() == 0) ready_.store(2);
  }

  FrameFn on_frame_;
  std::mutex preview_mutex_;
  std::vector<uint8_t> preview_;
  int preview_w_ = 0;
  int preview_h_ = 0;
  bool preview_fresh_ = false;
  std::chrono::steady_clock::time_point last_preview_{};
  std::atomic<bool> running_{false};
  std::atomic<int> ready_{0};  // 0 starting, 1 running, 2 failed
  std::thread thread_;
};

}  // namespace cloudora_camera

#endif  // _WIN32
#endif  // CLOUDORA_CAMERA_WIN_H
