package org.telegram.ox;

import android.content.Context;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.io.File;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * 聊天草稿的磁盘存储。
 *
 * <p>D02 要求「附件区域与键盘占用区域衔接；正文、光标和草稿保留，
 * 返回顺序明确」。
 *
 * <p>原来草稿只存在 {@code savedInstanceState} 里——那是进程内的临时
 * 状态，Activity 一销毁就没了。用户打了半句话按返回退到首页，再进来
 * 输入框是空的，草稿丢了。
 *
 * <p>这里按 agent id 存到磁盘，一个会话一份。存的是纯文本，不存光标
 * 位置——恢复时光标落在末尾，用户回来就能接着打。
 */
public final class OxDrafts {

    private static final String DIR = "oxdrafts";
    /** 草稿上限字符数。太长的多半是误粘贴，存着也没意义。 */
    private static final int MAX_CHARS = 8000;

    private OxDrafts() {
    }

    /** 存一份草稿。空内容等于删除。 */
    public static void save(@NonNull Context ctx, @NonNull String agentId,
                            @Nullable String text) {
        try {
            File dir = new File(ctx.getFilesDir(), DIR);
            if (!dir.exists() && !dir.mkdirs()) return;
            File f = new File(dir, safeName(agentId) + ".txt");
            if (text == null || text.trim().isEmpty()) {
                // 空草稿不留文件——不然目录里会堆一堆空文件。
                if (f.exists()) f.delete();
                return;
            }
            String clipped = text.length() > MAX_CHARS
                    ? text.substring(0, MAX_CHARS) : text;
            try (java.io.FileWriter w = new java.io.FileWriter(f, false)) {
                w.write(clipped);
            }
        } catch (Throwable t) {
            OxLog.ignorable("OxDrafts", "存草稿失败", t);
        }
    }

    /** 读一份草稿，没有返回 null。 */
    @Nullable
    public static String load(@NonNull Context ctx, @NonNull String agentId) {
        try {
            File f = new File(new File(ctx.getFilesDir(), DIR), safeName(agentId) + ".txt");
            if (!f.exists()) return null;
            StringBuilder sb = new StringBuilder();
            try (java.io.BufferedReader r = new java.io.BufferedReader(
                    new java.io.InputStreamReader(
                            new java.io.FileInputStream(f), "UTF-8"))) {
                String line;
                while ((line = r.readLine()) != null) {
                    if (sb.length() > 0) sb.append('\n');
                    sb.append(line);
                }
            }
            return sb.length() == 0 ? null : sb.toString();
        } catch (Throwable t) {
            OxLog.ignorable("OxDrafts", "读草稿失败", t);
            return null;
        }
    }

    /** 清一份草稿。 */
    public static void clear(@NonNull Context ctx, @NonNull String agentId) {
        save(ctx, agentId, null);
    }

    /** 列出所有草稿（调试用）。 */
    @NonNull
    public static Map<String, String> all(@NonNull Context ctx) {
        Map<String, String> out = new LinkedHashMap<>();
        try {
            File dir = new File(ctx.getFilesDir(), DIR);
            File[] files = dir.listFiles();
            if (files == null) return out;
            for (File f : files) {
                String n = f.getName();
                if (!n.endsWith(".txt")) continue;
                String id = n.substring(0, n.length() - 4);
                String text = load(ctx, id);
                if (text != null) out.put(id, text);
            }
        } catch (Throwable t) {
            OxLog.ignorable("OxDrafts", "列草稿失败", t);
        }
        return out;
    }

    /** agent id 转成安全文件名。 */
    @NonNull
    private static String safeName(@NonNull String agentId) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < agentId.length() && sb.length() < 64; i++) {
            char c = agentId.charAt(i);
            if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
                    || (c >= '0' && c <= '9') || c == '-' || c == '_') {
                sb.append(c);
            } else {
                sb.append('_');
            }
        }
        return sb.length() == 0 ? "default" : sb.toString();
    }
}
