cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES C CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME}
  "main.cc"
  "my_application.cc"
  "ox_open_files.cc"
  "ox_chat_clipboard.cc"
  "ox_terminal_channel.cc"
  "ox_pty_session.cc"
  "ox_secret_key.cc"
  "ox_vault_channel.cc"
  "ox_file_picker_channel.cc"
  "ox_document_writer.cc"
  "ox_device_discovery.cc"
  "ox_chat_notifications.cc"
  "ox_workspace_video_channel.cc"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the application ID.
add_definitions(-DAPPLICATION_ID="${APPLICATION_ID}")

# Add dependency libraries. Add any application-specific dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter)
pkg_check_modules(SECRET REQUIRED IMPORTED_TARGET libsecret-1)
find_package(OpenSSL 1.1.1 REQUIRED COMPONENTS Crypto)
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::GTK PkgConfig::SECRET OpenSSL::Crypto)
pkg_check_modules(MPV QUIET mpv>=2.0)
if(MPV_FOUND)
  target_compile_definitions(${BINARY_NAME} PRIVATE OX_HAVE_MPV)
  target_include_directories(${BINARY_NAME} PRIVATE ${MPV_INCLUDE_DIRS})
  target_link_libraries(${BINARY_NAME} PRIVATE ${CMAKE_DL_LIBS})
endif()

target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

set(OX_TERMINAL_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../TMessagesProj_Terminal/src/main/cpp")
file(GLOB OX_VTERM_SOURCES CONFIGURE_DEPENDS "${OX_TERMINAL_DIR}/libvterm/src/*.c")
add_library(ox_vterm STATIC ${OX_VTERM_SOURCES})
target_include_directories(ox_vterm PUBLIC "${OX_TERMINAL_DIR}" "${OX_TERMINAL_DIR}/libvterm/include")
target_compile_features(${BINARY_NAME} PRIVATE cxx_std_17)
target_link_libraries(${BINARY_NAME} PRIVATE ox_vterm)

add_executable(ox-linux-pty-test EXCLUDE_FROM_ALL tests/pty_session_test.cc ox_pty_session.cc)
target_include_directories(ox-linux-pty-test PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
target_link_libraries(ox-linux-pty-test PRIVATE ox_vterm PkgConfig::GTK)
target_compile_features(ox-linux-pty-test PRIVATE cxx_std_17)

add_executable(ox-linux-file-filter-test EXCLUDE_FROM_ALL tests/file_filter_test.cc ox_document_writer.cc)
target_link_libraries(ox-linux-file-filter-test PRIVATE flutter PkgConfig::GTK)
target_compile_features(ox-linux-file-filter-test PRIVATE cxx_std_17)

add_executable(ox-linux-open-files-test EXCLUDE_FROM_ALL tests/open_files_test.cc ox_chat_clipboard.cc)
target_link_libraries(ox-linux-open-files-test PRIVATE flutter PkgConfig::GTK)
target_compile_features(ox-linux-open-files-test PRIVATE cxx_std_17)
