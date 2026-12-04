#include "cloudora_calls.h"

#include <android/log.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <cstdlib>
#include <cstring>
#include <future>
#include <memory>
#include <string>
#include <vector>

#include "FakeAudioDeviceModule.h"
#include "Instance.h"
#include "aaudio_audio.h"
#include "third-party/json11.hpp"

#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, "cloudora_calls", __VA_ARGS__)

namespace {

struct Call {
  std::unique_ptr<tgcalls::Instance> instance;
  cloudora::AudioPair audio;
  std::shared_ptr<std::atomic<bool>> alive = std::make_shared<std::atomic<bool>>(true);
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
  call->audio = cloudora::CreateAAudioPair();
  const auto alive = call->alive;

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
    if (alive->load() && on_state) on_state(user, static_cast<int32_t>(state));
  };
  descriptor.signalingDataEmitted = [=](const std::vector<uint8_t>& data) {
    if (!alive->load() || !on_signal || data.empty()) return;
    auto* copy = static_cast<uint8_t*>(std::malloc(data.size()));
    if (copy == nullptr) return;
    std::memcpy(copy, data.data(), data.size());
    on_signal(user, copy, static_cast<int32_t>(data.size()));
  };

  tgcalls::FakeAudioDeviceModule::Options options;
  options.samples_per_sec = cloudora::kSampleRate;
  options.num_channels = cloudora::kChannels;
  descriptor.createAudioDeviceModule =
      tgcalls::FakeAudioDeviceModule::Creator(call->audio.renderer, call->audio.recorder, options);

  call->instance = tgcalls::Meta::Create(version, std::move(descriptor));
  if (!call->instance) {
    CopyError(error, error_capacity, "the call engine could not be created");
    return nullptr;
  }
  call->instance->setNetworkType(tgcalls::NetworkType::Unknown);
  call->instance->setMuteMicrophone(false);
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

void cc_stop(void* handle) {
  auto* call = static_cast<Call*>(handle);
  if (call == nullptr) return;
  call->alive->store(false);
  if (call->instance) {
    std::promise<void> done;
    auto future = done.get_future();
    call->instance->stop([&done](tgcalls::FinalState) { done.set_value(); });
    future.wait();
    call->instance.reset();
  }
  cloudora::StopAAudio(call->audio.io.get());
  delete call;
}

}  // extern "C"
