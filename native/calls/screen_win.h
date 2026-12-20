// Windows screen grabber (GDI, primary monitor) for group-call screen sharing.
// Pushes ~8 frames per second, at most 1280 px wide, into a Capturer.
#ifndef CLOUDORA_SCREEN_WIN_H
#define CLOUDORA_SCREEN_WIN_H
#ifdef _WIN32

#include <windows.h>

#include <atomic>
#include <chrono>
#include <memory>
#include <string>
#include <thread>
#include <vector>

#include "group_video.h"
#include "libyuv/scale_argb.h"

namespace cloudora_group {

// Visible top-level windows as JSON: [{"id":<hwnd>,"title":".."}].
inline std::string ListWindows() {
  struct Ctx {
    std::string out = "[";
    bool first = true;
  } ctx;
  EnumWindows(
      [](HWND h, LPARAM param) -> BOOL {
        auto* c = reinterpret_cast<Ctx*>(param);
        if (!IsWindowVisible(h) || IsIconic(h)) return TRUE;
        if (GetWindowLongW(h, GWL_EXSTYLE) & WS_EX_TOOLWINDOW) return TRUE;
        wchar_t title[256];
        const int n = GetWindowTextW(h, title, 256);
        if (n <= 0) return TRUE;
        char utf8[768];
        const int m = WideCharToMultiByte(CP_UTF8, 0, title, n, utf8, sizeof(utf8), nullptr, nullptr);
        if (m <= 0) return TRUE;
        std::string t;
        for (int i = 0; i < m; ++i) {
          const char ch = utf8[i];
          if (ch == '"' || ch == '\\') {
            t += '\\';
            t += ch;
          } else if (static_cast<unsigned char>(ch) >= 0x20) {
            t += ch;
          }
        }
        if (!c->first) c->out += ",";
        c->first = false;
        c->out += "{\"id\":" + std::to_string(reinterpret_cast<intptr_t>(h)) + ",\"title\":\"" + t +
                  "\"}";
        return TRUE;
      },
      reinterpret_cast<LPARAM>(&ctx));
  return ctx.out + "]";
}

// Grabs the primary monitor (hwnd == 0) or one window (PrintWindow).
class WinScreenGrabber {
 public:
  WinScreenGrabber(std::shared_ptr<Capturer> capturer, intptr_t hwnd = 0)
      : capturer_(std::move(capturer)), hwnd_(reinterpret_cast<HWND>(hwnd)) {}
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
    HDC screen = GetDC(nullptr);
    HDC mem = CreateCompatibleDC(screen);
    HBITMAP bitmap = nullptr;
    HGDIOBJ old = nullptr;
    void* bits = nullptr;
    int cw = 0, ch = 0;
    std::vector<uint8_t> scaled;
    while (running_.load()) {
      const auto begin = std::chrono::steady_clock::now();
      int sw = 0, sh = 0;
      if (hwnd_ == nullptr) {
        sw = GetSystemMetrics(SM_CXSCREEN);
        sh = GetSystemMetrics(SM_CYSCREEN);
      } else {
        if (!IsWindow(hwnd_)) break;  // window closed: stop sending
        RECT r{};
        if (IsIconic(hwnd_) || !GetWindowRect(hwnd_, &r)) {
          std::this_thread::sleep_for(std::chrono::milliseconds(250));
          continue;
        }
        sw = r.right - r.left;
        sh = r.bottom - r.top;
      }
      sw &= ~1;
      sh &= ~1;
      if (sw <= 0 || sh <= 0) {
        std::this_thread::sleep_for(std::chrono::milliseconds(250));
        continue;
      }
      if (sw != cw || sh != ch || bitmap == nullptr) {
        if (bitmap != nullptr) {
          SelectObject(mem, old);
          DeleteObject(bitmap);
          bitmap = nullptr;
        }
        BITMAPINFO info{};
        info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
        info.bmiHeader.biWidth = sw;
        info.bmiHeader.biHeight = -sh;  // top-down
        info.bmiHeader.biPlanes = 1;
        info.bmiHeader.biBitCount = 32;
        info.bmiHeader.biCompression = BI_RGB;
        bitmap = CreateDIBSection(screen, &info, DIB_RGB_COLORS, &bits, nullptr, 0);
        if (bitmap == nullptr || bits == nullptr) break;
        old = SelectObject(mem, bitmap);
        cw = sw;
        ch = sh;
      }
      bool ok;
      if (hwnd_ == nullptr) {
        ok = BitBlt(mem, 0, 0, sw, sh, screen, 0, 0, SRCCOPY | CAPTUREBLT) != 0;
      } else {
        ok = PrintWindow(hwnd_, mem, 2 /* PW_RENDERFULLCONTENT */) != 0;
      }
      if (ok) {
        const int tw = sw > 1280 ? 1280 : sw;
        const int th = (static_cast<int>(static_cast<long long>(sh) * tw / sw)) & ~1;
        scaled.resize(static_cast<size_t>(tw) * th * 4);
        libyuv::ARGBScale(static_cast<const uint8_t*>(bits), sw * 4, sw, sh, scaled.data(), tw * 4,
                          tw, th, libyuv::kFilterBilinear);
        capturer_->PushRgba(scaled.data(), tw * 4, tw, th, 0);
      }
      std::this_thread::sleep_until(begin + std::chrono::milliseconds(125));
    }
    if (bitmap != nullptr) {
      SelectObject(mem, old);
      DeleteObject(bitmap);
    }
    DeleteDC(mem);
    ReleaseDC(nullptr, screen);
  }

  std::shared_ptr<Capturer> capturer_;
  HWND hwnd_;
  std::atomic<bool> running_{false};
  std::thread thread_;
};

}  // namespace cloudora_group
#endif
#endif
