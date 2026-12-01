find_package(PkgConfig REQUIRED)
pkg_check_modules(DESKTOP_CONTROL REQUIRED IMPORTED_TARGET atspi-2 gio-2.0)

add_executable(ox-desktop-control ox_desktop_control.cc)
target_compile_features(ox-desktop-control PRIVATE cxx_std_17)
target_compile_options(ox-desktop-control PRIVATE -Wall -Werror)
target_include_directories(ox-desktop-control PRIVATE
  "${CMAKE_CURRENT_SOURCE_DIR}/../../native/desktop_control")
target_link_libraries(ox-desktop-control PRIVATE PkgConfig::DESKTOP_CONTROL)
