// Windows screen grabber (GDI, primary monitor) for group-call screen sharing.
// Pushes ~8 frames per second, at most 1280 px wide, into a Capturer.
#ifndef CLOUDORA_SCREEN_WIN_H
#define CLOUDORA_SCREEN_WIN_H
#ifdef _WIN32

#include <windows.h>

#include <atomic>
#include <chrono>
#include <memory>
#include <thread>
#include <vector>

#include "group_video.h"
#include "libyuv/scale_argb.h"

namespace cloudora_group {

class WinScreenGrabber {
 public:
  explicit WinScreenGrabber(std::shared_ptr<Capturer> capturer) : capturer_(std::move(capturer)) {}
  ~WinScreenGrabber() { Stop(); }

  void Start() {
    if (running_.exchange(true)) return;
    thread_ = std::thread([this] { Loop(); });
  }

  void Stop() {
    if (!running_.exchange(false)) return;
    if (thread_.joinable()) thread_.join();
  }

 private:
  void Loop() {
    SetProcessDPIAware();
    const int sw = GetSystemMetrics(SM_CXSCREEN);
    const int sh = GetSystemMetrics(SM_CYSCREEN);
    if (sw <= 0 || sh <= 0) return;
    HDC screen = GetDC(nullptr);
    HDC mem = CreateCompatibleDC(screen);
    BITMAPINFO info{};
    info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    info.bmiHeader.biWidth = sw;
    info.bmiHeader.biHeight = -sh;  // top-down
    info.bmiHeader.biPlanes = 1;
    info.bmiHeader.biBitCount = 32;
    info.bmiHeader.biCompression = BI_RGB;
    void* bits = nullptr;
    HBITMAP bitmap = CreateDIBSection(screen, &info, DIB_RGB_COLORS, &bits, nullptr, 0);
    if (bitmap == nullptr || bits == nullptr) {
      DeleteDC(mem);
      ReleaseDC(nullptr, screen);
      return;
    }
    const auto old = SelectObject(mem, bitmap);
    const int tw = sw > 1280 ? 1280 : (sw & ~1);
    const int th = (static_cast<int>(static_cast<long long>(sh) * tw / sw)) & ~1;
    std::vector<uint8_t> scaled(static_cast<size_t>(tw) * th * 4);
    while (running_.load()) {
      const auto begin = std::chrono::steady_clock::now();
      if (BitBlt(mem, 0, 0, sw, sh, screen, 0, 0, SRCCOPY | CAPTUREBLT)) {
        libyuv::ARGBScale(static_cast<const uint8_t*>(bits), sw * 4, sw, sh, scaled.data(), tw * 4,
                          tw, th, libyuv::kFilterBilinear);
        capturer_->PushRgba(scaled.data(), tw * 4, tw, th, 0);
      }
      std::this_thread::sleep_until(begin + std::chrono::milliseconds(125));
    }
    SelectObject(mem, old);
    DeleteObject(bitmap);
    DeleteDC(mem);
    ReleaseDC(nullptr, screen);
  }

  std::shared_ptr<Capturer> capturer_;
  std::atomic<bool> running_{false};
  std::thread thread_;
};

}  // namespace cloudora_group
#endif
#endif
