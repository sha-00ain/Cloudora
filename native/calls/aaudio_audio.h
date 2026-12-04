// Microphone and speaker through Android AAudio, plugged into tgcalls'
// FakeAudioDeviceModule (which asks for / delivers 10 ms frames).
#pragma once

#include <memory>

#include "FakeAudioDeviceModule.h"

namespace cloudora {

class AAudioIo;

struct AudioPair {
  std::shared_ptr<tgcalls::FakeAudioDeviceModule::Renderer> renderer;
  std::shared_ptr<tgcalls::FakeAudioDeviceModule::Recorder> recorder;
  std::shared_ptr<AAudioIo> io;  // keeps the streams alive
};

// Opens (lazily, on first use) the AAudio streams: 48 kHz, mono, 16-bit.
AudioPair CreateAAudioPair();

// Stops and closes the streams.
void StopAAudio(AAudioIo* io);

constexpr uint32_t kSampleRate = 48000;
constexpr uint32_t kChannels = 1;

}  // namespace cloudora
