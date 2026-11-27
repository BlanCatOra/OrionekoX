cmake_minimum_required(VERSION 3.13)
project(ox_operit_runtime LANGUAGES C)
include(FetchContent)
if(POLICY CMP0135)
  cmake_policy(SET CMP0135 NEW)
endif()

# Same QuickJS revision as quickjs-kt-android 1.0.18. Packagers can use
# FETCHCONTENT_SOURCE_DIR_OX_QUICKJS to build from an offline source tree.
FetchContent_Declare(ox_quickjs
  URL https://codeload.github.com/bellard/quickjs/tar.gz/04be246001599f5995fa2f2d8c91a0f198d3f34c
  URL_HASH SHA256=2a87ffcca6c870f764ce70a7736351bd7cff3dc1fb95a8fb059c260979f1e01a)
if(COMMAND FetchContent_MakeAvailable)
  FetchContent_MakeAvailable(ox_quickjs)
else()
  FetchContent_Populate(ox_quickjs)
endif()
file(STRINGS "${ox_quickjs_SOURCE_DIR}/VERSION" quickjs_version)
add_library(ox_quickjs_core STATIC
  "${ox_quickjs_SOURCE_DIR}/quickjs.c"
  "${ox_quickjs_SOURCE_DIR}/dtoa.c"
  "${ox_quickjs_SOURCE_DIR}/libregexp.c"
  "${ox_quickjs_SOURCE_DIR}/libunicode.c"
  "${ox_quickjs_SOURCE_DIR}/cutils.c")
target_compile_options(ox_quickjs_core PRIVATE -fwrapv)
target_include_directories(ox_quickjs_core PUBLIC "${ox_quickjs_SOURCE_DIR}")
target_compile_definitions(ox_quickjs_core PRIVATE _GNU_SOURCE CONFIG_VERSION="${quickjs_version}")

set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS bootstrap.js)
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/bootstrap.js" script HEX)
string(REGEX REPLACE "(..)" "0x\\1," script "${script}")
file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/bootstrap.h" "static const char bootstrap[] = {${script}0};\n")
add_executable(ox-operit-worker worker.c sandbox.c)
target_include_directories(ox-operit-worker PRIVATE "${CMAKE_CURRENT_BINARY_DIR}")
target_link_libraries(ox-operit-worker PRIVATE ox_quickjs_core m pthread dl)

if(CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
  include(CTest)
  if(BUILD_TESTING)
    add_executable(ox-operit-sandbox-test tests/sandbox_test.c sandbox.c)
    add_test(NAME operit_linux_isolation COMMAND ox-operit-sandbox-test)
  endif()
endif()
