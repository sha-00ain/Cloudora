// tg_owt links OpenH264 for H.264 video. Cloudora calls are voice only, so
// instead of building OpenH264 these stand-ins report "not available". WebRTC
// then simply does not offer H.264. (Signatures from OpenH264 codec_api.h.)
#include <cstdint>

class ISVCEncoder;
class ISVCDecoder;

extern "C" {
__attribute__((visibility("hidden"))) int WelsCreateSVCEncoder(ISVCEncoder** ppEncoder) {
  if (ppEncoder) *ppEncoder = nullptr;
  return 1;
}
__attribute__((visibility("hidden"))) void WelsDestroySVCEncoder(ISVCEncoder*) {}
__attribute__((visibility("hidden"))) long WelsCreateDecoder(ISVCDecoder** ppDecoder) {
  if (ppDecoder) *ppDecoder = nullptr;
  return 1;
}
__attribute__((visibility("hidden"))) void WelsDestroyDecoder(ISVCDecoder*) {}
}
