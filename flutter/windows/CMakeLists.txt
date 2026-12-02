# Project-level configuration.
cmake_minimum_required(VERSION 3.14)
project(orionekox LANGUAGES CXX)

# The name of the executable created for the application. Change this to change
# the on-disk name of your application.
set(BINARY_NAME "orionekox")

# Explicitly opt in to modern CMake behaviors to avoid warnings with recent
# versions of CMake.
cmake_policy(VERSION 3.14...3.25)

# Define build configuration option.
get_property(IS_MULTICONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
if(IS_MULTICONFIG)
  set(CMAKE_CONFIGURATION_TYPES "Debug;Profile;Release"
    CACHE STRING "" FORCE)
else()
  if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE "Debug" CACHE
      STRING "Flutter build mode" FORCE)
    set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
      "Debug" "Profile" "Release")
  endif()
endif()
# Define settings for the Profile build mode.
set(CMAKE_EXE_LINKER_FLAGS_PROFILE "${CMAKE_EXE_LINKER_FLAGS_RELEASE}")
set(CMAKE_SHARED_LINKER_FLAGS_PROFILE "${CMAKE_SHARED_LINKER_FLAGS_RELEASE}")
set(CMAKE_C_FLAGS_PROFILE "${CMAKE_C_FLAGS_RELEASE}")
set(CMAKE_CXX_FLAGS_PROFILE "${CMAKE_CXX_FLAGS_RELEASE}")

# Use Unicode for all projects.
add_definitions(-DUNICODE -D_UNICODE)

# Compilation settings that should be applied to most targets.
#
# Be cautious about adding new options here, as plugins use this function by
# default. In most cases, you should add new options to specific targets instead
# of modifying this function.
function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_17)
  target_compile_options(${TARGET} PRIVATE /W4 /WX /wd4100)
  target_compile_options(${TARGET} PRIVATE /EHsc)
  target_compile_definitions(${TARGET} PRIVATE "_HAS_EXCEPTIONS=0")
  target_compile_definitions(${TARGET} PRIVATE "$<$<CONFIG:Debug>:_DEBUG>")
endfunction()

# Flutter library and tool build rules.
set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

# Application build; see runner/CMakeLists.txt.
add_subdirectory("runner")
add_subdirectory("desktop_control")
add_executable(ox-voice-audio voice_audio/ox_voice_audio.cpp)
apply_standard_settings(ox-voice-audio)
target_compile_definitions(ox-voice-audio PRIVATE NOMINMAX _WIN32_WINNT=0x0a00)
target_link_libraries(ox-voice-audio PRIVATE ole32 uuid)
add_executable(ox cli/ox.cpp)
apply_standard_settings(ox)
target_compile_options(ox PRIVATE /GS- /Zl)
target_link_options(ox PRIVATE /ENTRY:OxEntry /SUBSYSTEM:CONSOLE /NODEFAULTLIB)
target_link_libraries(ox PRIVATE kernel32)
add_dependencies(${BINARY_NAME} ox-desktop-control ox-voice-audio ox)


# Generated plugin build rules, which manage building the plugins and adding
# them to the application.
include(flutter/generated_plugins.cmake)


# === Installation ===
# Support files are copied into place next to the executable, so that it can
# run in place. This is done instead of making a separate bundle (as on Linux)
# so that building and running from within Visual Studio will work.
set(BUILD_BUNDLE_DIR "$<TARGET_FILE_DIR:${BINARY_NAME}>")
# Make the "install" step default, as it's required to run.
set(CMAKE_VS_INCLUDE_INSTALL_TO_DEFAULT_BUILD 1)
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}")

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)
install(TARGETS ox RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}" COMPONENT Runtime)
install(TARGETS ox-desktop-control ox-voice-audio
  RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}/libexec" COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/../../tools/ox-harness-bridge.py"
  "${CMAKE_CURRENT_SOURCE_DIR}/../../tools/ox-cli.py"
  "${CMAKE_CURRENT_SOURCE_DIR}/../../tools/ox_backends.py"
  "${CMAKE_CURRENT_SOURCE_DIR}/../../tools/ox_backend_install.py"
  "${CMAKE_CURRENT_SOURCE_DIR}/../../tools/ox_native_profiles.py"
  "${CMAKE_CURRENT_SOURCE_DIR}/../../tools/ox_model_gateway.py"
  "${CMAKE_CURRENT_SOURCE_DIR}/../../tools/ox_gateway_credentials.py"
  "${CMAKE_CURRENT_SOURCE_DIR}/../../tools/ox_gateway_protocol.py"
  "${CMAKE_CURRENT_SOURCE_DIR}/../../tools/ox_gateway_replay.py"
  "${CMAKE_CURRENT_SOURCE_DIR}/../../tools/ox_tui.py"
  DESTINATION "${CMAKE_INSTALL_PREFIX}/libexec" COMPONENT Runtime)
install(DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/../../tools/vendor/tomli"
  DESTINATION "${CMAKE_INSTALL_PREFIX}/libexec/vendor" COMPONENT Runtime
  FILES_MATCHING PATTERN "*.py" PATTERN "LICENSE")
install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/../../TMessagesProj_Terminal/src/main/cpp/libvterm/LICENSE"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}/licenses" RENAME libvterm.txt COMPONENT Runtime)

set(CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS_SKIP TRUE)
include(InstallRequiredSystemLibraries)
set(OX_RUNTIME_LIBS ${CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS})
if(CMAKE_VS_PLATFORM_NAME STREQUAL "ARM64")
  list(FILTER OX_RUNTIME_LIBS EXCLUDE REGEX "vcruntime140_1[.]dll$")
endif()
if(OX_RUNTIME_LIBS)
  install(PROGRAMS ${OX_RUNTIME_LIBS}
    DESTINATION "${CMAKE_INSTALL_PREFIX}" COMPONENT Runtime)
  install(PROGRAMS ${OX_RUNTIME_LIBS}
    DESTINATION "${CMAKE_INSTALL_PREFIX}/libexec" COMPONENT Runtime)
endif()

if(PLUGIN_BUNDLED_LIBRARIES)
  install(FILES "${PLUGIN_BUNDLED_LIBRARIES}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

# Copy the native assets provided by the hook/build.dart from all packages.
set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/windows/")
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime)

# Fully re-copy the assets directory on each build to avoid having stale files
# from a previous install.
set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

# Install the AOT library on non-Debug builds only.
install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  CONFIGURATIONS Profile;Release
  COMPONENT Runtime)
