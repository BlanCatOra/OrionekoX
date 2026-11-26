package io.github.blancatora.orionekox.runtime;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Enumeration;
import java.util.List;
import java.util.Locale;
import java.util.zip.CRC32;
import java.util.zip.CheckedInputStream;
import java.util.zip.ZipEntry;
import java.util.zip.ZipFile;

/** 读取选定文件中的 Operit 角色卡。SQLite 解析使用应用私有目录中的临时副本。 */
final class OxOperitRoleArchive {
    private static final int MAX_ARCHIVE_BYTES = 64 * 1024 * 1024;
    private static final int MAX_JSON_BYTES = 4 * 1024 * 1024;
    private static final int MAX_JSON_FILES = 100;
    private static final String LEGACY_DATABASE = "characters-relational-v2.sqlite";
    private static final byte[] SQLITE_HEADER = "SQLite format 3\0".getBytes(StandardCharsets.US_ASCII);

    private OxOperitRoleArchive() {}

    interface DatabaseReader {
        String read(File database, int maxJsonBytes);
    }

    static List<String> read(InputStream source, File cacheDir, DatabaseReader databaseReader)
            throws IOException {
        BufferedInputStream input = new BufferedInputStream(source);
        byte[] header = new byte[SQLITE_HEADER.length];
        input.mark(header.length);
        int headerBytes = 0;
        while (headerBytes < header.length) {
            int count = input.read(header, headerBytes, header.length - headerBytes);
            if (count < 0) break;
            headerBytes += count;
        }
        input.reset();

        if (Arrays.equals(header, SQLITE_HEADER) && headerBytes == SQLITE_HEADER.length) {
            File database = File.createTempFile("operit-roles-", ".sqlite", cacheDir);
            try {
                try (OutputStream output = new FileOutputStream(database)) {
                    copyBounded(input, output, MAX_ARCHIVE_BYTES, "SQLite 角色库超过 64 MB");
                }
                return Collections.singletonList(databaseReader.read(database, MAX_JSON_BYTES));
            } finally {
                deleteDatabaseCopy(database);
            }
        }

        boolean zip = headerBytes >= 4 && header[0] == 'P' && header[1] == 'K'
                && ((header[2] == 3 && header[3] == 4) || (header[2] == 5 && header[3] == 6));
        if (!zip) {
            ByteArrayOutputStream output = new ByteArrayOutputStream();
            copyBounded(input, output, MAX_JSON_BYTES, "角色卡 JSON 总大小超过 4 MB");
            return Collections.singletonList(decode(output.toByteArray()));
        }

        File archive = File.createTempFile("operit-roles-", ".zip", cacheDir);
        try {
            try (OutputStream output = new FileOutputStream(archive)) {
                copyBounded(input, output, MAX_ARCHIVE_BYTES, "ZIP 文件超过 64 MB");
            }
            try (ZipFile file = new ZipFile(archive)) {
                return readRoleEntries(file, cacheDir, databaseReader);
            }
        } finally {
            archive.delete();
        }
    }

    private static List<String> readRoleEntries(ZipFile file, File cacheDir,
                                               DatabaseReader databaseReader) throws IOException {
        List<String> documents = new ArrayList<>();
        int remaining = MAX_JSON_BYTES;
        ZipEntry databaseEntry = null;
        Enumeration<? extends ZipEntry> entries = file.entries();
        while (entries.hasMoreElements()) {
            ZipEntry entry = entries.nextElement();
            if (entry.isDirectory()) continue;
            String entryName = entry.getName();
            if (isLegacyDatabase(entryName)) {
                if (databaseEntry != null) {
                    throw new IllegalArgumentException("请选择只包含一个 Operit2 SQLite 角色库的 ZIP");
                }
                databaseEntry = entry;
                continue;
            }
            if (!isRoleJson(entryName)) continue;
            if (documents.size() == MAX_JSON_FILES) {
                throw new IllegalArgumentException("ZIP 中的角色卡文件超过 100 个");
            }
            ByteArrayOutputStream output = new ByteArrayOutputStream();
            remaining -= copyZipEntry(file, entry, output, remaining, "角色卡 JSON 总大小超过 4 MB");
            documents.add(decode(output.toByteArray()));
        }
        if (databaseEntry != null) {
            String name = databaseEntry.getName();
            String parent = name.substring(0, name.lastIndexOf('/') + 1);
            if (file.getEntry(parent + "cards.preferences.json") == null) {
                documents.add(readDatabaseEntry(file, databaseEntry, cacheDir, databaseReader, remaining));
            }
        }
        if (documents.isEmpty()) {
            throw new IllegalArgumentException("ZIP 中没有可导入的 Operit 角色卡文件");
        }
        return documents;
    }

    private static boolean isLegacyDatabase(String name) {
        return name.equals(LEGACY_DATABASE) || name.endsWith('/' + LEGACY_DATABASE);
    }

    private static String readDatabaseEntry(ZipFile archive, ZipEntry entry, File cacheDir,
                                            DatabaseReader reader, int maxJsonBytes) throws IOException {
        File database = File.createTempFile("operit-roles-", ".sqlite", cacheDir);
        String sizeError = "SQLite 角色库与 WAL 合计超过 64 MB";
        try {
            int bytes;
            try (OutputStream output = new FileOutputStream(database)) {
                bytes = copyZipEntry(archive, entry, output, MAX_ARCHIVE_BYTES, sizeError);
            }
            ZipEntry wal = archive.getEntry(entry.getName() + "-wal");
            if (wal != null && wal.getSize() != 0) {
                try (OutputStream output = new FileOutputStream(database.getPath() + "-wal")) {
                    copyZipEntry(archive, wal, output, MAX_ARCHIVE_BYTES - bytes, sizeError);
                }
            }
            return reader.read(database, maxJsonBytes);
        } finally {
            deleteDatabaseCopy(database);
        }
    }

    private static void deleteDatabaseCopy(File database) {
        database.delete();
        for (String suffix : new String[]{"-wal", "-shm", "-journal"}) {
            new File(database.getPath() + suffix).delete();
        }
    }

    private static int copyZipEntry(ZipFile file, ZipEntry entry, OutputStream output,
                                    int limit, String sizeError) throws IOException {
        if (entry.getSize() > limit) throw new IllegalArgumentException(sizeError);
        try (CheckedInputStream input = new CheckedInputStream(file.getInputStream(entry), new CRC32())) {
            int bytes = copyBounded(input, output, limit, sizeError);
            if (bytes != entry.getSize() || input.getChecksum().getValue() != entry.getCrc()) {
                throw new IllegalArgumentException("ZIP 中的角色卡文件损坏");
            }
            return bytes;
        }
    }

    private static boolean isRoleJson(String name) {
        String path = '/' + name.toLowerCase(Locale.ROOT);
        String filename = path.substring(path.lastIndexOf('/') + 1);
        boolean library = (path.equals('/' + filename) || path.contains("/com.operit.character_cards/"))
                && (filename.equals("cards.preferences.json") || filename.equals("tags.preferences.json"));
        return filename.endsWith(".json")
                && (library || path.contains("/character_cards/")
                    || filename.equals("character_cards.preferences.json")
                    || filename.equals("character_cards.json")
                    || filename.startsWith("character_cards_backup_"));
    }

    private static String decode(byte[] bytes) throws IOException {
        return StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
    }

    private static int copyBounded(InputStream input, OutputStream output, int limit,
                                    String sizeError) throws IOException {
        byte[] buffer = new byte[8192];
        int written = 0;
        int bytesRead;
        while ((bytesRead = input.read(buffer)) != -1) {
            if (bytesRead > limit - written) throw new IllegalArgumentException(sizeError);
            output.write(buffer, 0, bytesRead);
            written += bytesRead;
        }
        return written;
    }
}
