// Video helpers for the group engine: a capturer that is fed frames by Dart
// (camera) or by a screen grabber, and a sink that turns decoded frames into
// RGBA for Dart. Header-only; included by cloudora_group.cpp only.
#ifndef CLOUDORA_GROUP_VIDEO_H
#define CLOUDORA_GROUP_VIDEO_H

#include <atomic>
#include <chrono>
#include <cstdlib>
#include <functional>
#include <memory>
#include <mutex>
#include <string>

#include "VideoCaptureInterface.h"
#include "api/video/i420_buffer.h"
#include "api/video/video_frame.h"
#include "api/video/video_sink_interface.h"
#include "libyuv/convert.h"
#include "libyuv/convert_argb.h"
#include "libyuv/rotate.h"
#include "libyuv/scale.h"

namespace cloudora_group {

class Capturer : public tgcalls::VideoCaptureInterface {
 public:
  void switchToDevice(std::string, bool) override {}
  void setState(tgcalls::VideoState state) override { state_ = state; }
  void setPreferredAspectRatio(float) override {}
  void setOutput(std::shared_ptr<rtc::VideoSinkInterface<webrtc::VideoFrame>> sink) override {
    std::lock_guard<std::mutex> lock(mutex_);
    sink_ = std::move(sink);
  }

  bool active() const { return state_ == tgcalls::VideoState::Active; }

  // Android camera frame (YUV_420_888).
  void PushYuv(const uint8_t* y, int ys, const uint8_t* u, int us, const uint8_t* v, int vs,
               int uv_pixel, int w, int h, int rotation) {
    auto sink = Sink(w, h);
    if (!sink) return;
    auto buffer = webrtc::I420Buffer::Create(w, h);
    libyuv::Android420ToI420(y, ys, u, us, v, vs, uv_pixel, buffer->MutableDataY(),
                             buffer->StrideY(), buffer->MutableDataU(), buffer->StrideU(),
                             buffer->MutableDataV(), buffer->StrideV(), w, h);
    Emit(sink, buffer, rotation);
  }

  // 32-bit frame. format 0: bytes B,G,R,A (Windows GDI); 1: bytes R,G,B,A (Android bitmap).
  void PushRgba(const uint8_t* data, int stride, int w, int h, int format) {
    auto sink = Sink(w, h);
    if (!sink || data == nullptr) return;
    auto buffer = webrtc::I420Buffer::Create(w, h);
    if (format == 0) {
      libyuv::ARGBToI420(data, stride, buffer->MutableDataY(), buffer->StrideY(),
                         buffer->MutableDataU(), buffer->StrideU(), buffer->MutableDataV(),
                         buffer->StrideV(), w, h);
    } else {
      libyuv::ABGRToI420(data, stride, buffer->MutableDataY(), buffer->StrideY(),
                         buffer->MutableDataU(), buffer->StrideU(), buffer->MutableDataV(),
                         buffer->StrideV(), w, h);
    }
    Emit(sink, buffer, 0);
  }

 private:
  std::shared_ptr<rtc::VideoSinkInterface<webrtc::VideoFrame>> Sink(int w, int h) {
    if (!active() || w <= 0 || h <= 0) return nullptr;
    std::lock_guard<std::mutex> lock(mutex_);
    return sink_;
  }

  void Emit(const std::shared_ptr<rtc::VideoSinkInterface<webrtc::VideoFrame>>& sink,
            const webrtc::scoped_refptr<webrtc::I420Buffer>& buffer, int rotation) {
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

  std::mutex mutex_;
  std::shared_ptr<rtc::VideoSinkInterface<webrtc::VideoFrame>> sink_;
  std::atomic<tgcalls::VideoState> state_{tgcalls::VideoState::Inactive};
};

// Remote frames -> RGBA (<= ~640 px wide, <= ~15 per second).
class RgbaSink : public rtc::VideoSinkInterface<webrtc::VideoFrame> {
 public:
  using Callback = std::function<void(const std::string& endpoint, int w, int h, uint8_t* rgba)>;

  RgbaSink(std::string endpoint, std::shared_ptr<std::atomic<bool>> alive, Callback callback)
      : endpoint_(std::move(endpoint)), alive_(std::move(alive)), callback_(std::move(callback)) {}

  void OnFrame(const webrtc::VideoFrame& frame) override {
    if (!alive_->load() || !callback_) return;
    const auto now = std::chrono::steady_clock::now();
    if (now - last_ < std::chrono::milliseconds(66)) return;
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
    callback_(endpoint_, w, h, rgba);
  }

 private:
  std::string endpoint_;
  std::shared_ptr<std::atomic<bool>> alive_;
  Callback callback_;
  std::chrono::steady_clock::time_point last_{};
};

}  // namespace cloudora_group

#endif
