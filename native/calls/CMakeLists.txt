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
file(GLOB TGCALLS_GROUP ${TGCALLS_SRC}/group/*.cpp)
set(TGCALLS_ALL ${TGCALLS_TOP} ${TGCALLS_V2} ${TGCALLS_UTILS} ${TGCALLS_GROUP}
    ${TGCALLS_SRC}/third-party/json11.cpp
    ${TGCALLS_SRC}/platform/fake/FakeInterface.cpp)
# Tests, and two v2 files tdesktop does not build (they pull in more of WebRTC
# than a voice call needs).
list(FILTER TGCALLS_ALL EXCLUDE REGEX "Test\\.cpp$")
list(FILTER TGCALLS_ALL EXCLUDE REGEX "InstanceV2CompatImpl\\.cpp$")
list(FILTER TGCALLS_ALL EXCLUDE REGEX "MtProtoDtlsTransport\\.cpp$")

set(WRAPPER_SOURCES cloudora_calls.cpp cloudora_group.cpp)
if(ANDROID)
  list(APPEND WRAPPER_SOURCES aaudio_audio.cpp openh264_stubs.cpp)
endif()
add_library(cloudora_calls SHARED ${TGCALLS_ALL} ${WRAPPER_SOURCES})

# rnnoise: Android compiles its C sources into the library; Windows links the
# static library built by scripts/native/build_calls_windows.ps1 (RNNOISE_LIB).
if(DEFINED RNNOISE_DIR)
  if(DEFINED RNNOISE_LIB)
    target_link_libraries(cloudora_calls PRIVATE ${RNNOISE_LIB})
  else()
    file(GLOB RNNOISE_SOURCES ${RNNOISE_DIR}/src/*.c)
    list(FILTER RNNOISE_SOURCES EXCLUDE REGEX "(dump|train|demo|test)")
    target_sources(cloudora_calls PRIVATE ${RNNOISE_SOURCES})
    target_include_directories(cloudora_calls PRIVATE ${RNNOISE_DIR}/src)
  endif()
  target_include_directories(cloudora_calls PRIVATE ${RNNOISE_DIR}/include)
else()
  message(FATAL_ERROR "RNNOISE_DIR is required (tgcalls includes rnnoise.h)")
endif()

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
  NDEBUG
  TGCALLS_USE_STD_OPTIONAL
  WEBRTC_APP_TDESKTOP)

if(ANDROID)
  target_compile_definitions(cloudora_calls PRIVATE
    WEBRTC_DUMMY_AUDIO_BUILD WEBRTC_POSIX WEBRTC_LINUX)
else()
  # Windows (MSVC): WebRTC's WASAPI audio device is used.
  target_compile_definitions(cloudora_calls PRIVATE
    WEBRTC_WIN _USE_MATH_DEFINES NOMINMAX WIN32_LEAN_AND_MEAN _CRT_SECURE_NO_WARNINGS _WINSOCKAPI_
    _SILENCE_ALL_CXX20_DEPRECATION_WARNINGS)
endif()

if(MSVC)
  target_compile_options(cloudora_calls PRIVATE /EHsc /bigobj /utf-8 /wd4244 /wd4267 /wd4996 /Zc:__cplusplus
    # Some tgcalls files use std::mutex without including <mutex> (it leaks in on libc++).
    $<$<COMPILE_LANGUAGE:CXX>:/FImutex>)
else()
  target_compile_options(cloudora_calls PRIVATE
    -Wno-deprecated-declarations -Wno-unused-function -Wno-ambiguous-reversed-operator
    -Wno-deprecated-volatile -Wno-unqualified-std-cast-call)
endif()

if(ANDROID)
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
else()
  # DEPS_PREFIX is the vcpkg "installed/<triplet>" directory (static libraries).
  file(GLOB_RECURSE OWT_LIBS ${OWT_BUILD}/*.lib)
  if(NOT OWT_LIBS)
    message(FATAL_ERROR "No tg_owt libraries under ${OWT_BUILD}")
  endif()
  file(GLOB DEP_LIBS
    ${DEPS_PREFIX}/lib/ssl.lib ${DEPS_PREFIX}/lib/libssl.lib
    ${DEPS_PREFIX}/lib/crypto.lib ${DEPS_PREFIX}/lib/libcrypto.lib
    ${DEPS_PREFIX}/lib/opus.lib ${DEPS_PREFIX}/lib/vpx.lib
    ${DEPS_PREFIX}/lib/openh264.lib ${DEPS_PREFIX}/lib/jpeg.lib
    ${DEPS_PREFIX}/lib/avcodec.lib ${DEPS_PREFIX}/lib/avformat.lib
    ${DEPS_PREFIX}/lib/swresample.lib ${DEPS_PREFIX}/lib/swscale.lib
    ${DEPS_PREFIX}/lib/avutil.lib)
  # tgcalls' gzip.cpp needs zlib. The vcpkg port's static library name differs
  # between versions (zlib.lib, zlibstatic.lib, z.lib, ...), so take any.
  file(GLOB ZLIB_LIBS
    ${DEPS_PREFIX}/lib/zlib*.lib ${DEPS_PREFIX}/lib/z.lib
    ${DEPS_PREFIX}/lib/zs.lib ${DEPS_PREFIX}/lib/libz*.lib)
  if(NOT ZLIB_LIBS)
    file(GLOB ALL_LIBS ${DEPS_PREFIX}/lib/*.lib)
    message(FATAL_ERROR "zlib library not found in ${DEPS_PREFIX}/lib; found: ${ALL_LIBS}")
  endif()
  message(STATUS "zlib: ${ZLIB_LIBS}")
  target_link_libraries(cloudora_calls PRIVATE
    ${OWT_LIBS} ${DEP_LIBS} ${ZLIB_LIBS}
    winmm ws2_32 secur32 dmoguids wmcodecdspuuid msdmo strmiids ole32 oleaut32 user32 gdi32
    shlwapi iphlpapi crypt32 bcrypt dwmapi advapi32 mfuuid mf mfplat mfreadwrite)
endif()
