cmake_minimum_required(VERSION 3.20)
project(oxworkspacearchive LANGUAGES C)

set(sources_archive "${CMAKE_CURRENT_SOURCE_DIR}/vendor/sources.tar.xz")
set(sources_sha256 "c22ddeadf4d50c05689ce980dacd7f4d39eb53555238807470662c4057bfe01d")
file(SHA256 "${sources_archive}" sources_actual)
if(NOT sources_actual STREQUAL sources_sha256)
  message(FATAL_ERROR "Workspace archive source bundle SHA-256 does not match")
endif()
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${sources_archive}")
set(sources_dir "${CMAKE_CURRENT_BINARY_DIR}/sources-${sources_sha256}")
if(NOT EXISTS "${sources_dir}/verified")
  file(MAKE_DIRECTORY "${sources_dir}")
  file(ARCHIVE_EXTRACT INPUT "${sources_archive}" DESTINATION "${sources_dir}")
  file(WRITE "${sources_dir}/verified" "${sources_sha256}\n")
endif()

find_package(ZLIB REQUIRED)

function(ox_workspace_archive_dependencies)
  set(BUILD_SHARED_LIBS OFF)
  set(CMAKE_POSITION_INDEPENDENT_CODE ON)

  set(XZ_THREADS no)
  set(XZ_NLS OFF)
  set(XZ_DOC OFF)
  set(XZ_TOOL_XZ OFF)
  set(XZ_TOOL_XZDEC OFF)
  set(XZ_TOOL_LZMADEC OFF)
  set(XZ_TOOL_LZMAINFO OFF)
  set(BUILD_TESTING OFF)
  add_subdirectory("${sources_dir}/xz-5.8.4" xz EXCLUDE_FROM_ALL)
  target_include_directories(liblzma INTERFACE "$<BUILD_INTERFACE:${sources_dir}/xz-5.8.4/src/liblzma/api>")

  set(bzip2_dir "${sources_dir}/bzip2-1.0.8")
  add_library(oxworkspace_bzip2 STATIC
    "${bzip2_dir}/blocksort.c"
    "${bzip2_dir}/bzlib.c"
    "${bzip2_dir}/compress.c"
    "${bzip2_dir}/crctable.c"
    "${bzip2_dir}/decompress.c"
    "${bzip2_dir}/huffman.c"
    "${bzip2_dir}/randtable.c")
  target_include_directories(oxworkspace_bzip2 PUBLIC "${bzip2_dir}")

  foreach(option IN ITEMS TEST TAR CPIO CAT UNZIP INSTALL OPENSSL MBEDTLS NETTLE
      MD LIBB2 LZ4 LZO ZSTD LIBXML2 BSDXML EXPAT PCREPOSIX PCRE2POSIX XATTR ACL ICONV)
    set(ENABLE_${option} OFF)
  endforeach()
  set(DONT_FAIL_ON_CRC_ERROR OFF)
  set(ENABLE_ZLIB ON)
  add_subdirectory("${sources_dir}/libarchive-3.8.11" libarchive EXCLUDE_FROM_ALL)

  foreach(dependency IN ITEMS liblzma oxworkspace_bzip2 archive_static)
    target_compile_options(${dependency} PRIVATE -Os -ffunction-sections -fdata-sections)
  endforeach()
endfunction()

ox_workspace_archive_dependencies()

add_library(oxworkspacearchive SHARED ox_workspace_archive.c)
target_compile_features(oxworkspacearchive PRIVATE c_std_11)
target_compile_options(oxworkspacearchive PRIVATE
  -Wall -Wextra -Os -fvisibility=hidden -ffunction-sections -fdata-sections)
target_link_libraries(oxworkspacearchive PRIVATE archive_static ZLIB::ZLIB)
target_link_options(oxworkspacearchive PRIVATE
  -Wl,--gc-sections,--exclude-libs,ALL,-z,defs,-z,relro,-z,now)
if(ANDROID)
  target_link_options(oxworkspacearchive PRIVATE -Wl,-z,max-page-size=16384)
endif()

if(NOT ANDROID AND CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
  enable_testing()
  add_executable(oxworkspacearchive_test test/entry_test.c)
  target_include_directories(oxworkspacearchive_test PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
  target_link_libraries(oxworkspacearchive_test PRIVATE oxworkspacearchive ZLIB::ZLIB)
  add_test(NAME workspace_archive_entry_budget
    COMMAND oxworkspacearchive_test
      "${CMAKE_CURRENT_SOURCE_DIR}/test/symbolic-link.7z"
      "${CMAKE_CURRENT_SOURCE_DIR}/test/compressed.rar")
endif()
