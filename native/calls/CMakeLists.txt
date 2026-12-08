# Builds libcloudora_calls.so: tgcalls (LGPL-3.0) + the small Cloudora wrapper,
# linked with a pre-built tg_owt (WebRTC, BSD-3-Clause) and its dependencies.
# Driven by scripts/native/build_calls_android.sh; every path comes from there.
cmake_minimum_required(VERSION 3.22)
project(cloudora_calls LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)

foreach(var TGCALLS_DIR OWT_SRC OWT_BUILD DEPS_PREFIX)
  if(NOT DEFINED ${var})
    message(FATAL_ERROR "${var} is required")
  endif()
endforeach()

set(TGCALLS_SRC ${TGCALLS_DIR}/tgcalls)

file(GLOB TGCALLS_TOP ${TGCALLS_SRC}/*.cpp)
file(GLOB TGCALLS_V2 ${TGCALLS_SRC}/v2/*.cpp)
file(GLOB TGCALLS_UTILS ${TGCALLS_SRC}/utils/*.cpp)
set(TGCALLS_ALL ${TGCALLS_TOP} ${TGCALLS_V2} ${TGCALLS_UTILS}
    ${TGCALLS_SRC}/third-party/json11.cpp
    ${TGCALLS_SRC}/platform/fake/FakeInterface.cpp)
# Tests, and two v2 files tdesktop does not build (they pull in more of WebRTC
# than a voice call needs).
list(FILTER TGCALLS_ALL EXCLUDE REGEX "Test\\.cpp$")
list(FILTER TGCALLS_ALL EXCLUDE REGEX "InstanceV2CompatImpl\\.cpp$")
list(FILTER TGCALLS_ALL EXCLUDE REGEX "MtProtoDtlsTransport\\.cpp$")

add_library(cloudora_calls SHARED
  ${TGCALLS_ALL}
  cloudora_calls.cpp
  aaudio_audio.cpp
  openh264_stubs.cpp)

target_include_directories(cloudora_calls PRIVATE
  ${CMAKE_CURRENT_SOURCE_DIR}
  ${TGCALLS_DIR}
  ${TGCALLS_SRC}
  ${OWT_SRC}/src
  ${OWT_SRC}/src/third_party/abseil-cpp
  ${OWT_SRC}/src/third_party/libyuv/include
  ${DEPS_PREFIX}/include
  ${DEPS_PREFIX}/include/opus
  ${DEPS_PREFIX}/include/wels)

# Same definitions tg_owt's own build uses (cmake/libwebrtcbuild.cmake), plus
# the ones tdesktop adds for tgcalls. Android reports as "Android" to CMake, so
# WEBRTC_LINUX is added by hand (it is what the POSIX code paths test for).
target_compile_definitions(cloudora_calls PRIVATE
  WEBRTC_ENABLE_PROTOBUF=0
  WEBRTC_APM_DEBUG_DUMP=0
  WEBRTC_USE_BUILTIN_ISAC_FLOAT
  WEBRTC_OPUS_VARIABLE_COMPLEXITY=0
  WEBRTC_OPUS_SUPPORT_120MS_PTIME=1
  WEBRTC_EXCLUDE_BUILT_IN_SSL_ROOT_CERTS
  WEBRTC_INCLUDE_INTERNAL_AUDIO_DEVICE
  WEBRTC_USE_H264
  WEBRTC_LIBRARY_IMPL
  WEBRTC_NON_STATIC_TRACE_EVENT_HANDLERS=1
  WEBRTC_HAVE_DCSCTP
  WEBRTC_HAVE_SCTP
  NO_MAIN_THREAD_WRAPPING
  HAVE_WEBRTC_VIDEO
  RTC_ENABLE_H265
  RTC_ENABLE_VP9
  RTC_DISABLE_TRACE_EVENTS
  BWE_TEST_LOGGING_COMPILE_TIME_ENABLE=0
  WEBRTC_DUMMY_AUDIO_BUILD
  WEBRTC_POSIX
  WEBRTC_LINUX
  NDEBUG
  TGCALLS_USE_STD_OPTIONAL
  WEBRTC_APP_TDESKTOP)

target_compile_options(cloudora_calls PRIVATE
  -Wno-deprecated-declarations -Wno-unused-function -Wno-ambiguous-reversed-operator
  -Wno-deprecated-volatile -Wno-unqualified-std-cast-call)

# Everything tg_owt built (its own archive plus libyuv, abseil, srtp, crc32c,
# pffft, rnnoise ...). Grouped because they reference each other.
file(GLOB_RECURSE OWT_LIBS ${OWT_BUILD}/*.a)
if(NOT OWT_LIBS)
  message(FATAL_ERROR "No tg_owt archives under ${OWT_BUILD}")
endif()

set(DEP_LIBS
  ${DEPS_PREFIX}/lib/libssl.a
  ${DEPS_PREFIX}/lib/libcrypto.a
  ${DEPS_PREFIX}/lib/libopus.a
  ${DEPS_PREFIX}/lib/libvpx.a
  ${DEPS_PREFIX}/lib/libjpeg.a
  ${DEPS_PREFIX}/lib/libavcodec.a
  ${DEPS_PREFIX}/lib/libavformat.a
  ${DEPS_PREFIX}/lib/libswresample.a
  ${DEPS_PREFIX}/lib/libswscale.a
  ${DEPS_PREFIX}/lib/libavutil.a)

target_link_libraries(cloudora_calls PRIVATE
  -Wl,--start-group ${OWT_LIBS} ${DEP_LIBS} -Wl,--end-group
  aaudio android log z dl m)

target_link_options(cloudora_calls PRIVATE
  -Wl,--gc-sections -Wl,--exclude-libs,ALL -Wl,-z,max-page-size=16384)
