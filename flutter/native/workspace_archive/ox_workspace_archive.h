// SPDX-License-Identifier: AGPL-3.0-or-later

#ifndef OX_WORKSPACE_ARCHIVE_H
#define OX_WORKSPACE_ARCHIVE_H

#include <stddef.h>
#include <stdint.h>

#if defined(__GNUC__)
#define OX_AR_API __attribute__((visibility("default")))
#else
#define OX_AR_API
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef struct ox_archive ox_archive;

enum ox_archive_format { OX_AR_7Z = 1, OX_AR_RAR = 2 };
enum ox_archive_entry_kind { OX_AR_REGULAR = 1, OX_AR_DIRECTORY = 2, OX_AR_OTHER = 3 };
enum ox_archive_result {
    OX_AR_OK = 0,
    OX_AR_EOF = 1,
    OX_AR_ARGUMENTS = -1,
    OX_AR_FORMAT = -2,
    OX_AR_CHANGED = -3,
    OX_AR_LIMIT = -4,
    OX_AR_ENCRYPTED = -5,
    OX_AR_SPLIT = -6,
    OX_AR_UNSUPPORTED = -7,
    OX_AR_CORRUPT = -8,
    OX_AR_NAME = -9,
    OX_AR_INCOMPLETE = -10,
};

typedef struct ox_archive_entry {
    uint32_t ordinal;
    uint32_t kind;
    uint64_t size;
    const char *path;
    uint32_t path_bytes;
} ox_archive_entry;

// 路径须由调用方解析为受管原件，expected_bytes 来自原件清单。
OX_AR_API int32_t ox_ar_open_path(const char *path, uint64_t expected_bytes,
    uint32_t format, uint64_t byte_budget, uint32_t timeout_ms, ox_archive **out);
// 借用内存，不复制。调用方在关闭读取器前一直保留缓冲区。
OX_AR_API int32_t ox_ar_open_bytes(const uint8_t *bytes, uint64_t length,
    uint32_t format, uint64_t byte_budget, uint32_t timeout_ms, ox_archive **out);
// 路径使用 UTF-8，指针可用到下一次 next 或 close。ordinal 从 0 开始，size 为成员可读取的字节数。
OX_AR_API int32_t ox_ar_next(ox_archive *reader, ox_archive_entry *out);
// 每次读入 1 到 65536 字节，count 输出为 0 时表示当前成员已读完。
OX_AR_API int32_t ox_ar_read(ox_archive *reader, uint8_t *output,
    uint32_t capacity, uint32_t *count);
// 提前结束扫描也可核对文件描述符与原路径的当前状态。
OX_AR_API int32_t ox_ar_check_source(ox_archive *reader);
OX_AR_API void ox_ar_close(ox_archive *reader);
OX_AR_API const char *ox_ar_detail(const ox_archive *reader);

#ifdef __cplusplus
}
#endif

#endif
