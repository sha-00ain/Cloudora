# Static rnnoise (xiph, BSD-3-Clause) for tgcalls' noise suppression.
# Windows: built on its own with clang-cl because rnnoise uses C99 variable
# length arrays that MSVC's C compiler rejects. Driven by
# scripts/native/build_calls_windows.ps1.
cmake_minimum_required(VERSION 3.22)
project(rnnoise_lib LANGUAGES C)

if(NOT DEFINED RNNOISE_DIR)
  message(FATAL_ERROR "RNNOISE_DIR is required")
endif()

file(GLOB RNNOISE_SOURCES ${RNNOISE_DIR}/src/*.c)
list(FILTER RNNOISE_SOURCES EXCLUDE REGEX "(dump|train|demo|test)")
if(NOT RNNOISE_SOURCES)
  message(FATAL_ERROR "No rnnoise sources under ${RNNOISE_DIR}/src")
endif()

add_library(rnnoise STATIC ${RNNOISE_SOURCES})
target_include_directories(rnnoise PUBLIC ${RNNOISE_DIR}/include PRIVATE ${RNNOISE_DIR}/src)
set_target_properties(rnnoise PROPERTIES POSITION_INDEPENDENT_CODE ON)
