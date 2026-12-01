cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES C CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
  "main.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "ox_file_picker.cpp"
  "ox_vault.cpp"
  "ox_pty_session.cpp"
  "ox_terminal_channel.cpp"
  "ox_workspace_player.cpp"
  "ox_workspace_media_channel.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})
target_compile_options(${BINARY_NAME} PRIVATE "$<$<COMPILE_LANGUAGE:CXX>:/utf-8>")

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX" "_WIN32_WINNT=0x0a00")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE dwmapi crypt32 ole32 uuid version)
target_link_libraries(${BINARY_NAME} PRIVATE mfplat mfuuid oleaut32 windowscodecs bcrypt delayimp)
target_link_options(${BINARY_NAME} PRIVATE /DELAYLOAD:mfplat.dll)
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

set(OX_TERMINAL_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../TMessagesProj_Terminal/src/main/cpp")
file(GLOB OX_VTERM_SOURCES CONFIGURE_DEPENDS "${OX_TERMINAL_DIR}/libvterm/src/*.c")
add_library(ox_vterm STATIC ${OX_VTERM_SOURCES})
set_target_properties(ox_vterm PROPERTIES C_STANDARD 11 C_STANDARD_REQUIRED YES)
target_include_directories(ox_vterm PUBLIC "${OX_TERMINAL_DIR}" "${OX_TERMINAL_DIR}/libvterm/include")
target_link_libraries(${BINARY_NAME} PRIVATE ox_vterm)

add_executable(ox-windows-pty-test EXCLUDE_FROM_ALL
  "tests/pty_session_test.cpp" "ox_pty_session.cpp")
target_compile_features(ox-windows-pty-test PRIVATE cxx_std_17)
target_compile_definitions(ox-windows-pty-test PRIVATE NOMINMAX UNICODE _UNICODE _WIN32_WINNT=0x0a00)
target_include_directories(ox-windows-pty-test PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
target_link_libraries(ox-windows-pty-test PRIVATE ox_vterm version)
set_target_properties(ox-windows-pty-test PROPERTIES
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/checks")

add_executable(ox-windows-workspace-player-test EXCLUDE_FROM_ALL
  "tests/workspace_player_test.cpp" "ox_workspace_player.cpp")
apply_standard_settings(ox-windows-workspace-player-test)
target_compile_definitions(ox-windows-workspace-player-test PRIVATE NOMINMAX _WIN32_WINNT=0x0a00)
target_compile_options(ox-windows-workspace-player-test PRIVATE /utf-8)
target_include_directories(ox-windows-workspace-player-test PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
target_link_libraries(ox-windows-workspace-player-test PRIVATE
  mfplat mfuuid ole32 oleaut32 windowscodecs bcrypt delayimp)
target_link_options(ox-windows-workspace-player-test PRIVATE /DELAYLOAD:mfplat.dll)
set_target_properties(ox-windows-workspace-player-test PROPERTIES
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/checks")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
