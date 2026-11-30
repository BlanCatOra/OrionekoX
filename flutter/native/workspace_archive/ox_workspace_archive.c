// SPDX-License-Identifier: AGPL-3.0-or-later

#define _GNU_SOURCE

#include "ox_workspace_archive.h"

#include <archive.h>
#include <archive_entry.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <locale.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include <zlib.h>

#define OX_CHUNK (64U << 10)
#define OX_INPUT_BYTES (128U << 20)
#define OX_EXPANDED_BYTES (32U << 20)
#define OX_NAME_BYTES 2048U
#define OX_ENTRY_COUNT 8192U
#define OX_RATIO 200U
#define OX_EMPTY_BLOCKS 256U

struct ox_archive {
    struct archive *handle;
    struct stat original_stat;
    locale_t utf8;
    const uint8_t *data;
    char *path;
    int fd;
    int32_t issue;
    uint32_t entries;
    bool has_entry;
    bool end;
    uint64_t source_size;
    uint64_t offset;
    uint64_t source_budget;
    uint64_t source_total;
    uint64_t expanded_limit;
    uint64_t declared_total;
    uint64_t expanded_total;
    uint64_t entry_size;
    uint64_t entry_read;
    const uint8_t *block;
    size_t block_remaining;
    int64_t deadline_ms;
    uint8_t input[OX_CHUNK];
    uint8_t drain[OX_CHUNK];
    char name[OX_NAME_BYTES + 1];
};

static uint64_t min_u64(uint64_t a, uint64_t b)
{
    return a < b ? a : b;
}

static int64_t monotonic_ms(void)
{
    struct timespec now;
    if (clock_gettime(CLOCK_MONOTONIC, &now) != 0) return -1;
    return now.tv_sec * INT64_C(1000) + now.tv_nsec / 1000000;
}

static int32_t fail(ox_archive *reader, int32_t code)
{
    if (reader->issue == OX_AR_OK) reader->issue = code;
    return reader->issue;
}

static int32_t active(ox_archive *reader)
{
    if (reader->issue != OX_AR_OK) return reader->issue;
    int64_t now = monotonic_ms();
    if (now < 0 || now >= reader->deadline_ms) return fail(reader, OX_AR_LIMIT);
    return OX_AR_OK;
}

static bool same_stat(const struct stat *a, const struct stat *b)
{
    return S_ISREG(b->st_mode) && a->st_dev == b->st_dev && a->st_ino == b->st_ino &&
        a->st_size == b->st_size && a->st_mtim.tv_sec == b->st_mtim.tv_sec &&
        a->st_mtim.tv_nsec == b->st_mtim.tv_nsec && a->st_ctim.tv_sec == b->st_ctim.tv_sec &&
        a->st_ctim.tv_nsec == b->st_ctim.tv_nsec;
}

int32_t ox_ar_check_source(ox_archive *reader)
{
    if (!reader) return OX_AR_ARGUMENTS;
    if (reader->fd >= 0) {
        struct stat opened, named;
        if (fstat(reader->fd, &opened) != 0 || lstat(reader->path, &named) != 0 ||
            !same_stat(&reader->original_stat, &opened) || !same_stat(&reader->original_stat, &named))
            return OX_AR_CHANGED;
    }
    return active(reader);
}

static ssize_t random_read(ox_archive *reader, void *buffer, size_t length, uint64_t offset)
{
    if (reader->data) {
        memcpy(buffer, reader->data + offset, length);
        return (ssize_t)length;
    }
    ssize_t n;
    do {
        n = pread(reader->fd, buffer, length, (off_t)offset);
    } while (n < 0 && errno == EINTR && active(reader) == OX_AR_OK);
    return n;
}

static la_ssize_t read_input(struct archive *archive, void *opaque, const void **out)
{
    ox_archive *reader = opaque;
    if (active(reader) != OX_AR_OK) {
        archive_set_error(archive, EFBIG, "Workspace archive deadline exceeded");
        return -1;
    }
    size_t count = (size_t)min_u64(reader->source_size - reader->offset, OX_CHUNK);
    if (count > reader->source_budget - reader->source_total) {
        fail(reader, OX_AR_LIMIT);
        archive_set_error(archive, EFBIG, "Workspace archive input budget exceeded");
        return -1;
    }
    ssize_t n = 0;
    if (reader->data) {
        *out = reader->data + reader->offset;
        n = (ssize_t)count;
    } else {
        *out = reader->input;
        n = random_read(reader, reader->input, count, reader->offset);
        if (n < 0 || (n == 0 && count != 0)) {
            fail(reader, OX_AR_CHANGED);
            archive_set_error(archive, EIO, "Could not read workspace archive original");
            return -1;
        }
    }
    reader->source_total += (uint64_t)n;
    reader->offset += (uint64_t)n;
    return (la_ssize_t)n;
}

static la_int64_t seek_input(struct archive *archive, void *opaque, la_int64_t delta, int whence)
{
    ox_archive *reader = opaque;
    if (active(reader) != OX_AR_OK) return ARCHIVE_FATAL;
    int64_t origin;
    switch (whence) {
    case SEEK_SET: origin = 0; break;
    case SEEK_CUR: origin = (int64_t)reader->offset; break;
    case SEEK_END: origin = (int64_t)reader->source_size; break;
    default: return ARCHIVE_FAILED;
    }
    if (delta < -origin || delta > (int64_t)reader->source_size - origin) {
        archive_set_error(archive, EINVAL, "Workspace archive seek is outside input");
        return ARCHIVE_FAILED;
    }
    reader->offset = (uint64_t)(origin + delta);
    return (la_int64_t)reader->offset;
}

static uint64_t le(const uint8_t *source, unsigned count)
{
    uint64_t value = 0;
    for (unsigned i = 0; i < count; ++i) value |= (uint64_t)source[i] << (i * 8);
    return value;
}

static int32_t match_format(ox_archive *reader, uint32_t format, bool *rar5)
{
    uint8_t prefix[32];
    size_t size = (size_t)min_u64(sizeof(prefix), reader->source_size);
    if (random_read(reader, prefix, size, 0) != (ssize_t)size) return OX_AR_CHANGED;
    if (format == OX_AR_7Z) {
        if (size < 6 || memcmp(prefix, "\x37\x7a\xbc\xaf\x27\x1c", 6) != 0) return OX_AR_FORMAT;
        if (size < 32) return OX_AR_INCOMPLETE;
        if (prefix[6] != 0 || crc32(0, prefix + 12, 20) != le(prefix + 8, 4)) return OX_AR_CORRUPT;
        uint64_t end = reader->source_size - sizeof(prefix);
        uint64_t offset = le(prefix + 12, 8);
        uint64_t size_next = le(prefix + 20, 8);
        if (offset > end || size_next > end - offset) return OX_AR_INCOMPLETE;
        return OX_AR_OK;
    }
    if (size < 7 || memcmp(prefix, "Rar!\x1a\x07", 6) != 0) return OX_AR_FORMAT;
    if (prefix[6] == 0) return OX_AR_OK;
    if (size < 8 || prefix[6] != 1 || prefix[7] != 0) return OX_AR_FORMAT;
    *rar5 = true;
    return OX_AR_OK;
}

static int32_t archive_issue(ox_archive *reader, const struct archive_entry *entry)
{
    int32_t result = active(reader);
    if (result != OX_AR_OK) return result;
    if ((entry && archive_entry_is_encrypted((struct archive_entry *)entry)) ||
        archive_read_has_encrypted_entries(reader->handle) > 0) return fail(reader, OX_AR_ENCRYPTED);
    switch (archive_errno(reader->handle)) {
    case EFBIG: return fail(reader, OX_AR_LIMIT);
    case EXDEV: return fail(reader, OX_AR_SPLIT);
    case ENOTSUP: return fail(reader, OX_AR_UNSUPPORTED);
    case EILSEQ: return fail(reader, OX_AR_NAME);
    default: break;
    }
    const char *detail = archive_error_string(reader->handle);
    if (detail && (strstr(detail, "codec is unsupported") || strstr(detail, "Unsupported form")))
        return fail(reader, OX_AR_UNSUPPORTED);
    return fail(reader, OX_AR_CORRUPT);
}

static int32_t allocate_reader(uint64_t size, uint32_t format, uint64_t budget,
    uint32_t timeout_ms, ox_archive **out)
{
    if (!out) return OX_AR_ARGUMENTS;
    *out = NULL;
    if (!size || size > OX_INPUT_BYTES || !budget || budget > OX_EXPANDED_BYTES ||
        !timeout_ms || timeout_ms > 30000 || (format != OX_AR_7Z && format != OX_AR_RAR))
        return OX_AR_ARGUMENTS;
    int64_t now = monotonic_ms();
    if (now < 0) return OX_AR_LIMIT;
    ox_archive *reader = calloc(1, sizeof(*reader));
    if (!reader) return OX_AR_LIMIT;
    reader->fd = -1;
    reader->utf8 = newlocale(LC_CTYPE_MASK, "C.UTF-8", (locale_t)0);
    if (!reader->utf8) {
        reader->utf8 = newlocale(LC_CTYPE_MASK, "en_US.UTF-8", (locale_t)0);
        if (!reader->utf8) {
            free(reader);
            return OX_AR_NAME;
        }
    }
    reader->source_size = size;
    reader->source_budget = 4 * size + 2 * OX_CHUNK;
    uint64_t scaled = OX_RATIO * size;
    reader->expanded_limit = min_u64(budget, scaled > 2 * OX_CHUNK ? scaled : 2 * OX_CHUNK);
    reader->deadline_ms = now + timeout_ms;
    *out = reader;
    return OX_AR_OK;
}

static int32_t open_reader(ox_archive *reader, uint32_t format)
{
    bool rar5 = false;
    int32_t code = match_format(reader, format, &rar5);
    if (code != OX_AR_OK) return code;
    reader->handle = archive_read_new();
    if (!reader->handle) return OX_AR_LIMIT;
    if (archive_read_support_filter_none(reader->handle) != ARCHIVE_OK) return OX_AR_CORRUPT;
    int installed = format == OX_AR_7Z ? archive_read_support_format_7zip(reader->handle) :
        (rar5 ? archive_read_support_format_rar5(reader->handle) : archive_read_support_format_rar(reader->handle));
    if (installed != ARCHIVE_OK) return OX_AR_CORRUPT;
    if (archive_read_set_callback_data(reader->handle, reader) != ARCHIVE_OK ||
        archive_read_set_read_callback(reader->handle, read_input) != ARCHIVE_OK ||
        archive_read_set_seek_callback(reader->handle, seek_input) != ARCHIVE_OK)
        return OX_AR_CORRUPT;
    locale_t previous = uselocale(reader->utf8);
    if (!previous) return OX_AR_NAME;
    int native = archive_read_open1(reader->handle);
    uselocale(previous);
    if (native != ARCHIVE_OK) return archive_issue(reader, NULL);
    return active(reader);
}

int32_t ox_ar_open_path(const char *path, uint64_t expected_bytes, uint32_t format,
    uint64_t byte_budget, uint32_t timeout_ms, ox_archive **out)
{
    if (!out) return OX_AR_ARGUMENTS;
    *out = NULL;
    if (!path || path[0] != '/' || strnlen(path, PATH_MAX) == PATH_MAX) return OX_AR_ARGUMENTS;
    ox_archive *reader = NULL;
    int32_t code = allocate_reader(expected_bytes, format, byte_budget, timeout_ms, &reader);
    if (code != OX_AR_OK) return code;
    reader->path = strdup(path);
    char resolved[PATH_MAX];
    if (reader->path == NULL) code = OX_AR_LIMIT;
    else if (!realpath(path, resolved) || strcmp(path, resolved) != 0) code = OX_AR_CHANGED;
    else {
        reader->fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
        if (reader->fd < 0 || fstat(reader->fd, &reader->original_stat) != 0 ||
            !S_ISREG(reader->original_stat.st_mode) || (uint64_t)reader->original_stat.st_size != expected_bytes)
            code = OX_AR_CHANGED;
        else if ((code = ox_ar_check_source(reader)) == OX_AR_OK)
            code = open_reader(reader, format);
    }
    if (code != OX_AR_OK) {
        ox_ar_close(reader);
        return code;
    }
    *out = reader;
    return OX_AR_OK;
}

int32_t ox_ar_open_bytes(const uint8_t *bytes, uint64_t length, uint32_t format,
    uint64_t byte_budget, uint32_t timeout_ms, ox_archive **out)
{
    if (!out) return OX_AR_ARGUMENTS;
    *out = NULL;
    if (!bytes || length > OX_EXPANDED_BYTES) return OX_AR_ARGUMENTS;
    ox_archive *reader = NULL;
    int32_t code = allocate_reader(length, format, byte_budget, timeout_ms, &reader);
    if (code != OX_AR_OK) return code;
    reader->data = bytes;
    code = open_reader(reader, format);
    if (code != OX_AR_OK) {
        ox_ar_close(reader);
        return code;
    }
    *out = reader;
    return OX_AR_OK;
}

int32_t ox_ar_read(ox_archive *reader, uint8_t *output, uint32_t capacity, uint32_t *count)
{
    if (!count) return OX_AR_ARGUMENTS;
    *count = 0;
    if (!reader || !output || !capacity || capacity > OX_CHUNK) return OX_AR_ARGUMENTS;
    int32_t code = active(reader);
    if (code != OX_AR_OK || !reader->has_entry) return code;
    unsigned empty_blocks = 0;
    while (reader->block_remaining == 0) {
        const void *block = NULL;
        size_t length = 0;
        la_int64_t offset = (la_int64_t)reader->entry_read;
        int native = archive_read_data_block(reader->handle, &block, &length, &offset);
        if ((code = active(reader)) != OX_AR_OK) return code;
        if (native == ARCHIVE_EOF) {
            if (reader->entry_read != reader->entry_size)
                return fail(reader, OX_AR_CORRUPT);
            reader->has_entry = false;
            return OX_AR_OK;
        }
        if (native != ARCHIVE_OK) return archive_issue(reader, NULL);
        if (offset < 0 || (uint64_t)offset != reader->entry_read ||
            length > reader->entry_size - reader->entry_read)
            return fail(reader, OX_AR_CORRUPT);
        // RAR5 解码时可能先返回保持原偏移的空块。
        if (!length) {
            if (++empty_blocks == OX_EMPTY_BLOCKS) return fail(reader, OX_AR_LIMIT);
            continue;
        }
        if (!block) return fail(reader, OX_AR_CORRUPT);
        if (length > reader->expanded_limit - reader->expanded_total)
            return fail(reader, OX_AR_LIMIT);
        reader->block = block;
        reader->block_remaining = length;
    }
    uint32_t bytes = (uint32_t)min_u64(capacity, reader->block_remaining);
    memcpy(output, reader->block, bytes);
    reader->block += bytes;
    reader->block_remaining -= bytes;
    reader->entry_read += bytes;
    reader->expanded_total += bytes;
    *count = bytes;
    return OX_AR_OK;
}

static int32_t next_entry(ox_archive *reader, ox_archive_entry *out)
{
    if (!reader || !out) return OX_AR_ARGUMENTS;
    memset(out, 0, sizeof(*out));
    int32_t code = active(reader);
    if (code != OX_AR_OK) return code;
    while (reader->has_entry) {
        uint32_t discarded;
        code = ox_ar_read(reader, reader->drain, OX_CHUNK, &discarded);
        if (code != OX_AR_OK) return code;
    }
    if (reader->end) return OX_AR_EOF;
    struct archive_entry *entry = NULL;
    int native = archive_read_next_header(reader->handle, &entry);
    if ((code = active(reader)) != OX_AR_OK) return code;
    if (native == ARCHIVE_EOF) {
        code = ox_ar_check_source(reader);
        if (code != OX_AR_OK) return fail(reader, code);
        reader->end = true;
        return OX_AR_EOF;
    }
    if (native != ARCHIVE_OK || !entry || archive_entry_is_encrypted(entry))
        return archive_issue(reader, entry);
    if (reader->entries >= OX_ENTRY_COUNT) return fail(reader, OX_AR_LIMIT);
    const char *name = archive_entry_pathname_utf8(entry);
    size_t name_bytes = name ? strnlen(name, OX_NAME_BYTES + 1) : 0;
    if (!name_bytes || name_bytes > OX_NAME_BYTES) return fail(reader, OX_AR_NAME);
    memcpy(reader->name, name, name_bytes + 1);
    unsigned file_type = archive_entry_filetype(entry);
    bool regular = file_type == AE_IFREG && archive_entry_hardlink(entry) == NULL;
    uint32_t kind = regular ? OX_AR_REGULAR : (file_type == AE_IFDIR ? OX_AR_DIRECTORY : OX_AR_OTHER);
    int64_t size = archive_entry_size(entry);
    if (size < 0 || (regular && !archive_entry_size_is_set(entry))) return fail(reader, OX_AR_CORRUPT);
    if ((uint64_t)size > reader->expanded_limit - reader->declared_total)
        return fail(reader, OX_AR_LIMIT);
    reader->declared_total += (uint64_t)size;
    reader->entry_size = (uint64_t)size;
    reader->entry_read = 0;
    reader->has_entry = true;
    reader->block_remaining = 0;
    *out = (ox_archive_entry){reader->entries++, kind, (uint64_t)size, reader->name, (uint32_t)name_bytes};
    return OX_AR_OK;
}

int32_t ox_ar_next(ox_archive *reader, ox_archive_entry *out)
{
    if (!reader || !out) return OX_AR_ARGUMENTS;
    locale_t previous = uselocale(reader->utf8);
    if (!previous) return fail(reader, OX_AR_NAME);
    int32_t code = next_entry(reader, out);
    uselocale(previous);
    return code;
}

void ox_ar_close(ox_archive *reader)
{
    if (!reader) return;
    if (reader->handle) archive_read_free(reader->handle);
    if (reader->utf8) freelocale(reader->utf8);
    if (reader->fd >= 0) close(reader->fd);
    free(reader->path);
    free(reader);
}

const char *ox_ar_detail(const ox_archive *reader)
{
    return reader && reader->handle ? archive_error_string(reader->handle) : NULL;
}
