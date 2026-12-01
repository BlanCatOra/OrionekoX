add_executable(ox-desktop-control ox_desktop_control.cpp)
target_compile_features(ox-desktop-control PRIVATE cxx_std_17)
target_compile_definitions(ox-desktop-control PRIVATE
  NOMINMAX UNICODE _UNICODE _WIN32_WINNT=0x0a00)
if(MSVC)
  target_compile_options(ox-desktop-control PRIVATE /W4 /WX /EHsc /utf-8)
endif()
target_link_libraries(ox-desktop-control PRIVATE dwmapi ole32 oleaut32)

add_executable(ox-windows-desktop-control-fixture EXCLUDE_FROM_ALL fixture.cpp)
target_compile_features(ox-windows-desktop-control-fixture PRIVATE cxx_std_17)
target_compile_definitions(ox-windows-desktop-control-fixture PRIVATE
  NOMINMAX UNICODE _UNICODE _WIN32_WINNT=0x0a00)
if(MSVC)
  target_compile_options(ox-windows-desktop-control-fixture PRIVATE /W4 /WX /EHsc /utf-8)
endif()
set_target_properties(ox-windows-desktop-control-fixture PROPERTIES
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/checks")
