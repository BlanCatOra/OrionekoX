cmake_minimum_required(VERSION 3.16)
project(oxterminal LANGUAGES C CXX)
set(CMAKE_C_STANDARD 99)
set(CMAKE_CXX_STANDARD 17)

file(GLOB VTERM_SOURCES CONFIGURE_DEPENDS libvterm/src/*.c)

add_library(oxterminal SHARED oxterminal.cpp ${VTERM_SOURCES})
target_include_directories(oxterminal PRIVATE libvterm/include libvterm/src)
target_compile_options(oxterminal PRIVATE -Wall -Wextra -fvisibility=hidden)
target_link_options(oxterminal PRIVATE -Wl,-z,max-page-size=16384)

# N-02：C++ 终端测试。
#
# 只在 host 构建时启用——Android 交叉编译没有 main() 入口，也不该把
# 测试二进制塞进 APK。
if(NOT ANDROID)
    enable_testing()

    add_executable(oxterminal_test
            ${CMAKE_CURRENT_SOURCE_DIR}/../../test/cpp/terminal_test.cpp
            ${VTERM_SOURCES})
    target_include_directories(oxterminal_test PRIVATE libvterm/include libvterm/src)
    target_compile_options(oxterminal_test PRIVATE -Wall -Wextra)
    # 测试直接 include oxterminal.cpp，需要 JNI 头。
    find_package(JNI QUIET)
    if(JNI_FOUND)
        target_include_directories(oxterminal_test PRIVATE ${JNI_INCLUDE_DIRS})
    endif()

    # N-02：ASAN 检测内存问题。用 -DOXTERMINAL_ASAN=ON 打开。
    option(OXTERMINAL_ASAN "Build terminal tests with AddressSanitizer" OFF)
    if(OXTERMINAL_ASAN)
        target_compile_options(oxterminal_test PRIVATE -fsanitize=address -fno-omit-frame-pointer)
        target_link_options(oxterminal_test PRIVATE -fsanitize=address)
    endif()

    add_test(NAME oxterminal_test COMMAND oxterminal_test)
endif()
