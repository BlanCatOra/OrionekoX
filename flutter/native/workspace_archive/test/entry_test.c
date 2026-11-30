// SPDX-License-Identifier: AGPL-3.0-or-later

#include "ox_workspace_archive.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <zlib.h>

static void require(int condition, const char *message)
{
    if (condition) return;
    fprintf(stderr, "%s\n", message);
    exit(1);
}

static ox_archive *open_fixture(const char *path, uint32_t format, uint64_t budget)
{
    struct stat info;
    require(stat(path, &info) == 0, "fixture is present");
    ox_archive *reader = NULL;
    require(ox_ar_open_path(path, (uint64_t)info.st_size, format,
        budget, 3000, &reader) == OX_AR_OK, "fixture opens");
    return reader;
}

static void test_symbolic_link(const char *path)
{
    const char target[] = "target.txt";
    ox_archive *reader = open_fixture(path, OX_AR_7Z, 200);
    ox_archive_entry entry;
    require(ox_ar_next(reader, &entry) == OX_AR_OK, "link is listed");
    require(entry.ordinal == 0 && entry.kind == OX_AR_OTHER,
        "link is classified as a special entry");
    require(entry.path_bytes == 8 && memcmp(entry.path, "shortcut", 8) == 0,
        "entry name is preserved");
    require(entry.size == sizeof(target) - 1,
        "link payload is included in the declared expansion budget");
    uint8_t bytes[sizeof(target)];
    uint32_t count = 0;
    uint32_t total = 0;
    while (total < entry.size) {
        require(ox_ar_read(reader, bytes + total, 2, &count) == OX_AR_OK && count > 0,
            "link payload can be consumed in bounded chunks");
        total += count;
    }
    require(total == entry.size && memcmp(bytes, target, total) == 0,
        "link payload matches its declared size");
    require(ox_ar_read(reader, bytes, sizeof(bytes), &count) == OX_AR_OK && count == 0,
        "reading stops at the declared entry boundary");
    require(ox_ar_next(reader, &entry) == OX_AR_EOF, "archive ends after the link");
    ox_ar_close(reader);

    reader = open_fixture(path, OX_AR_7Z, sizeof(target) - 2);
    require(ox_ar_next(reader, &entry) == OX_AR_LIMIT,
        "insufficient expansion budget is rejected before exposing the member");
    ox_ar_close(reader);

    reader = open_fixture(path, OX_AR_7Z, 200);
    require(ox_ar_next(reader, &entry) == OX_AR_OK &&
            ox_ar_next(reader, &entry) == OX_AR_EOF,
        "skipping the link consumes its declared payload and finishes the archive");
    ox_ar_close(reader);
}

static void test_rar5(const char *path)
{
    ox_archive *reader = open_fixture(path, OX_AR_RAR, 4000);
    ox_archive_entry entry;
    require(ox_ar_next(reader, &entry) == OX_AR_OK && entry.kind == OX_AR_REGULAR &&
            entry.size == 1200 && entry.path_bytes == 8 && memcmp(entry.path, "test.bin", 8) == 0,
        "RAR5 member is present");
    uint32_t count = 0;
    uint32_t total = 0;
    uint8_t bytes[256];
    uLong crc = crc32(0, Z_NULL, 0);
    do {
        require(ox_ar_read(reader, bytes, sizeof(bytes), &count) == OX_AR_OK,
            "RAR5 payload is read through empty decoder blocks");
        crc = crc32(crc, bytes, count);
        total += count;
    } while (count);
    require(total == entry.size && crc == 0x7cca70cd,
        "RAR5 content matches its declared size and checksum");
    require(ox_ar_next(reader, &entry) == OX_AR_EOF, "RAR5 archive ends");
    ox_ar_close(reader);
}

int main(int argc, char **argv)
{
    require(argc == 3, "provide the symbolic-link and RAR5 fixtures");
    test_symbolic_link(argv[1]);
    test_rar5(argv[2]);
    return 0;
}
