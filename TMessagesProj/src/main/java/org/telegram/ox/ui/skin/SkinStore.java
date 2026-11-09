package org.telegram.ox.ui.skin;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStreamWriter;
import java.io.Writer;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;

/**
 * 皮肤文档的落盘与读取。
 *
 * <p><b>目录布局</b>（{@code filesDir} 下）：
 * <pre>
 * oxskin/
 *   oxui.json          当前 OxUI 文档
 *   telegram.json      当前 Telegram 原生文档
 *   presets/           命名预设，一个预设一个 .json
 *   backups/           用户备份
 * </pre>
 *
 * <p><b>原子写入</b>：先写 {@code .tmp}，再 rename 覆盖。断电或崩溃不会留下半截文件。
 *
 * <p><b>旧数据不删</b>：迁移只读旧 prefs，不清理，留到 G5。
 */
public final class SkinStore {

    private static final String DIR_ROOT = "oxskin";
    private static final String DIR_PRESETS = "presets";
    private static final String DIR_BACKUPS = "backups";
    private static final String TMP_SUFFIX = ".tmp";

    private final File root;

    public SkinStore(@NonNull File filesDir) {
        this.root = new File(filesDir, DIR_ROOT);
    }

    // ---------- 目录 ----------

    @NonNull
    public File rootDir() {
        return root;
    }

    @NonNull
    public File presetsDir() {
        return new File(root, DIR_PRESETS);
    }

    @NonNull
    public File backupsDir() {
        return new File(root, DIR_BACKUPS);
    }

    private void ensureDirs() {
        if (!root.exists()) root.mkdirs();
        File p = presetsDir();
        if (!p.exists()) p.mkdirs();
        File b = backupsDir();
        if (!b.exists()) b.mkdirs();
    }

    // ---------- 当前文档 ----------

    @NonNull
    private File currentFile(@NonNull String target) {
        String name = SkinDocument.TARGET_TELEGRAM.equals(target) ? "telegram.json" : "oxui.json";
        return new File(root, name);
    }

    /** 保存当前文档。 */
    public boolean saveCurrent(@NonNull SkinDocument doc) {
        ensureDirs();
        return writeAtomic(currentFile(doc.target), doc.toJson());
    }

    /** 读当前文档，没有返回 null。 */
    @Nullable
    public SkinDocument loadCurrent(@NonNull String target) {
        File f = currentFile(target);
        if (!f.exists()) return null;
        JSONObject o = readJson(f);
        return o == null ? null : SkinDocument.fromJson(o);
    }

    // ---------- 命名预设 ----------

    /** 保存命名预设。文件名用预设 id。 */
    public boolean savePreset(@NonNull SkinDocument doc) {
        String id = doc.id();
        if (id.isEmpty()) return false;
        ensureDirs();
        return writeAtomic(new File(presetsDir(), safeName(id) + ".json"), doc.toJson());
    }

    /** 列出所有命名预设的 id。 */
    @NonNull
    public List<String> listPresets() {
        List<String> out = new ArrayList<>();
        File dir = presetsDir();
        if (!dir.exists()) return out;
        File[] files = dir.listFiles();
        if (files == null) return out;
        for (File f : files) {
            String n = f.getName();
            if (n.endsWith(".json")) out.add(n.substring(0, n.length() - 5));
        }
        return out;
    }

    /** 读一个命名预设。 */
    @Nullable
    public SkinDocument loadPreset(@NonNull String id) {
        File f = new File(presetsDir(), safeName(id) + ".json");
        if (!f.exists()) return null;
        JSONObject o = readJson(f);
        return o == null ? null : SkinDocument.fromJson(o);
    }

    /** 删一个命名预设。 */
    public boolean deletePreset(@NonNull String id) {
        File f = new File(presetsDir(), safeName(id) + ".json");
        return f.exists() && f.delete();
    }

    // ---------- 备份 ----------

    /** 备份当前文档，文件名带时间戳。返回备份文件，失败返回 null。 */
    @Nullable
    public File backup(@NonNull SkinDocument doc, long timestamp) {
        ensureDirs();
        String name = safeName(doc.id().isEmpty() ? "skin" : doc.id())
                + "-" + timestamp + ".json";
        File f = new File(backupsDir(), name);
        return writeAtomic(f, doc.toJson()) ? f : null;
    }

    /**
     * 读一份备份（P03）。
     *
     * <p>备份文件是 {@link #backup} 写出来的，路径由调用方从
     * {@link #listBackups} 拿到。读不出返回 null，不抛。
     */
    @Nullable
    public SkinDocument readBackup(@NonNull File f) {
        if (!f.exists()) return null;
        JSONObject o = readJson(f);
        return o == null ? null : SkinDocument.fromJson(o);
    }

    /** 列出备份文件，新的在前。 */
    @NonNull
    public List<File> listBackups() {
        List<File> out = new ArrayList<>();
        File dir = backupsDir();
        if (!dir.exists()) return out;
        File[] files = dir.listFiles();
        if (files == null) return out;
        for (File f : files) {
            if (f.getName().endsWith(".json")) out.add(f);
        }
        out.sort((a, b) -> Long.compare(b.lastModified(), a.lastModified()));
        return out;
    }

    // ---------- 读写 ----------

    /**
     * 原子写入：先写 {@code .tmp}，再 rename。
     *
     * <p>rename 在同一分区上是原子的，所以要么是旧文件，要么是新文件，不会有半截。
     */
    private boolean writeAtomic(@NonNull File target, @NonNull JSONObject content) {
        File tmp = new File(target.getParentFile(), target.getName() + TMP_SUFFIX);
        Writer w = null;
        try {
            File parent = target.getParentFile();
            if (parent != null && !parent.exists()) parent.mkdirs();

            FileOutputStream fos = new FileOutputStream(tmp);
            w = new OutputStreamWriter(fos, StandardCharsets.UTF_8);
            w.write(content.toString(2));
            w.flush();
            ((FileOutputStream) fos).getFD().sync();
            w.close();
            w = null;

            if (target.exists() && !target.delete()) {
                return false;
            }
            return tmp.renameTo(target);
        } catch (Exception e) {
            return false;
        } finally {
            if (w != null) {
                try {
                    w.close();
                } catch (IOException ignored) {
                }
            }
            if (tmp.exists()) tmp.delete();
        }
    }

    @Nullable
    private JSONObject readJson(@NonNull File f) {
        try {
            byte[] buf = new byte[(int) f.length()];
            java.io.FileInputStream in = new java.io.FileInputStream(f);
            int read = 0;
            while (read < buf.length) {
                int n = in.read(buf, read, buf.length - read);
                if (n < 0) break;
                read += n;
            }
            in.close();
            return new JSONObject(new String(buf, 0, read, StandardCharsets.UTF_8));
        } catch (Exception e) {
            return null;
        }
    }

    /** 文件名安全化：只留字母数字、横线、下划线、点。 */
    @NonNull
    private static String safeName(@NonNull String s) {
        StringBuilder sb = new StringBuilder(s.length());
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
                    || (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.') {
                sb.append(c);
            } else {
                sb.append('_');
            }
        }
        return sb.toString();
    }
}
