package org.telegram.ox;

import android.content.Context;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.io.File;
import java.io.FileOutputStream;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;

/**
 * G-05：本地备份。
 *
 * <p>备份文件存 {@code files/backups/<timestamp>.zip}，不上传，用户可导出。
 *
 * <p>备份内容（G-05 明确要求带大小）：
 * <ul>
 *   <li>对话：{@code files/ox_chat_dialogs}</li>
 *   <li>设置：{@code shared_prefs}</li>
 *   <li>Agent 配置：{@code files/oxagents}</li>
 *   <li>记忆：{@code files/ox_memory}</li>
 * </ul>
 *
 * <p>为什么自己写 zip 而不是用 SAF：G-05 要求「备份到 files/backups」，
 * 那是应用私有目录，不需要用户选位置。导出到外部存储是另一个动作。
 */
public final class OxLocalBackup {

    private OxLocalBackup() {}

    /** 备份目录名。 */
    public static final String DIR = "backups";

    /** 备份内容的一项。 */
    public static final class Part {
        @NonNull public final String name;
        @NonNull public final String path;
        public final long bytes;

        Part(@NonNull String name, @NonNull String path, long bytes) {
            this.name = name;
            this.path = path;
            this.bytes = bytes;
        }

        /** 人类可读大小。 */
        @NonNull
        public String sizeText() {
            return human(bytes);
        }
    }

    /** 一次备份的结果。 */
    public static final class Snapshot {
        @NonNull public final File file;
        public final long bytes;
        public final long at;
        @NonNull public final List<Part> parts;

        Snapshot(@NonNull File file, long bytes, long at, @NonNull List<Part> parts) {
            this.file = file;
            this.bytes = bytes;
            this.at = at;
            this.parts = parts;
        }

        /** 时间文本，如 2026-11-11 20:15。 */
        @NonNull
        public String timeText() {
            return new SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.getDefault())
                    .format(new Date(at));
        }

        /** 大小文本。 */
        @NonNull
        public String sizeText() {
            return human(bytes);
        }
    }

    /** 备份根目录，不存在时创建。 */
    @NonNull
    public static File dir(@NonNull Context c) {
        File d = new File(c.getFilesDir(), DIR);
        if (!d.exists()) {
            //noinspection ResultOfMethodCallIgnored
            d.mkdirs();
        }
        return d;
    }

    /**
     * 备份内容清单（G-05：对话 / 设置 / Agent 配置 / 记忆，每项带大小）。
     *
     * <p>只统计存在的内容，不存在的项大小记 0。
     */
    @NonNull
    public static List<Part> parts(@NonNull Context c) {
        List<Part> out = new ArrayList<>();
        out.add(new Part("对话", "files/ox_chat_dialogs",
                sizeOf(new File(c.getFilesDir(), "ox_chat_dialogs"))));
        out.add(new Part("设置", "shared_prefs",
                sizeOf(new File(c.getFilesDir().getParentFile(), "shared_prefs"))));
        out.add(new Part("Agent 配置", "files/oxagents",
                sizeOf(new File(c.getFilesDir(), "oxagents"))));
        out.add(new Part("记忆", "files/ox_memory",
                sizeOf(new File(c.getFilesDir(), "ox_memory"))));
        return out;
    }

    /** 最近一次备份，没有则 null。 */
    @Nullable
    public static Snapshot latest(@NonNull Context c) {
        File[] all = list(c);
        return all.length == 0 ? null : read(c, all[0]);
    }

    /** 所有备份，按时间倒序（最新在前）。 */
    @NonNull
    public static File[] list(@NonNull Context c) {
        File[] all = dir(c).listFiles((d, n) -> n != null && n.endsWith(".zip"));
        if (all == null || all.length == 0) return new File[0];
        Arrays.sort(all, Comparator.comparingLong(File::lastModified).reversed());
        return all;
    }

    /** 从文件读成 Snapshot（不重新打包，只读元信息）。 */
    @NonNull
    public static Snapshot read(@NonNull Context c, @NonNull File f) {
        return new Snapshot(f, f.length(), f.lastModified(), parts(c));
    }

    /**
     * 立即备份。
     *
     * <p>在调用线程同步执行——调用方负责放到后台线程。
     *
     * @return 备份结果，失败时抛异常由调用方处理
     */
    @NonNull
    public static Snapshot backup(@NonNull Context c) throws Exception {
        File d = dir(c);
        String stamp = new SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US)
                .format(new Date());
        File out = new File(d, stamp + ".zip");

        List<Part> parts = parts(c);
        try (ZipOutputStream zos = new ZipOutputStream(new FileOutputStream(out))) {
            for (Part p : parts) {
                File src = resolve(c, p.path);
                if (src == null || !src.exists()) continue;
                if (src.isDirectory()) {
                    addDir(zos, src, p.path);
                } else {
                    addFile(zos, src, p.path);
                }
            }
            // 清单文件，恢复时用来核对
            zos.putNextEntry(new ZipEntry("backup-manifest.txt"));
            StringBuilder sb = new StringBuilder();
            sb.append("OrionekoX backup\n");
            sb.append("at=").append(new SimpleDateFormat("yyyy-MM-dd HH:mm:ss",
                    Locale.US).format(new Date())).append('\n');
            for (Part p : parts) {
                sb.append(p.name).append('=').append(p.bytes).append('\n');
            }
            zos.write(sb.toString().getBytes("UTF-8"));
            zos.closeEntry();
        }
        return new Snapshot(out, out.length(), out.lastModified(), parts);
    }

    /** 删一个备份。 */
    public static boolean delete(@NonNull File f) {
        return f.exists() && f.delete();
    }

    // ── 内部 ──

    @Nullable
    private static File resolve(@NonNull Context c, @NonNull String path) {
        if (path.startsWith("files/")) {
            return new File(c.getFilesDir(), path.substring("files/".length()));
        }
        if ("shared_prefs".equals(path)) {
            return new File(c.getFilesDir().getParentFile(), "shared_prefs");
        }
        return new File(c.getFilesDir().getParentFile(), path);
    }

    private static void addDir(@NonNull ZipOutputStream zos, @NonNull File dir,
                               @NonNull String prefix) throws Exception {
        File[] kids = dir.listFiles();
        if (kids == null) return;
        for (File k : kids) {
            String name = prefix + "/" + k.getName();
            if (k.isDirectory()) {
                addDir(zos, k, name);
            } else {
                addFile(zos, k, name);
            }
        }
    }

    private static void addFile(@NonNull ZipOutputStream zos, @NonNull File f,
                                @NonNull String name) throws Exception {
        zos.putNextEntry(new ZipEntry(name));
        try (java.io.FileInputStream in = new java.io.FileInputStream(f)) {
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) > 0) {
                zos.write(buf, 0, n);
            }
        }
        zos.closeEntry();
    }

    private static long sizeOf(@Nullable File f) {
        if (f == null || !f.exists()) return 0;
        if (f.isFile()) return f.length();
        File[] kids = f.listFiles();
        if (kids == null) return 0;
        long sum = 0;
        for (File k : kids) sum += sizeOf(k);
        return sum;
    }

    /** 字节数转人类可读。 */
    @NonNull
    public static String human(long bytes) {
        if (bytes < 1024) return bytes + " B";
        if (bytes < 1024 * 1024) {
            return String.format(Locale.US, "%.1f KB", bytes / 1024.0);
        }
        if (bytes < 1024L * 1024 * 1024) {
            return String.format(Locale.US, "%.1f MB", bytes / (1024.0 * 1024));
        }
        return String.format(Locale.US, "%.2f GB", bytes / (1024.0 * 1024 * 1024));
    }
}
