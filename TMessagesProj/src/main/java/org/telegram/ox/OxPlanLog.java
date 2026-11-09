package org.telegram.ox;

import android.content.Context;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.File;
import java.util.ArrayList;
import java.util.List;

/**
 * 计划执行记录。
 *
 * <p>R04 要求「权限和组件计划与实际检测、授权、安装对应，结束后可回看
 * 真实结果」。
 *
 * <p>原来组件安装结果只在弹窗里显示一次，关掉就没了；权限授权也没有
 * 任何历史。用户想回头看「上次装了什么、成功了几个」做不到。
 *
 * <p>这里把三类事件都记下来：
 * <ul>
 *   <li>{@link Kind#PERMISSION} 权限申请结果</li>
 *   <li>{@link Kind#PACKAGE} 组件安装结果</li>
 *   <li>{@link Kind#CONTAINER} 容器安装结果</li>
 * </ul>
 *
 * <p>只记事实：什么时候、对什么、结果如何。不记「应该怎样」——那是计划，
 * 计划在别处。这里存的是执行后的真实结果。
 */
public final class OxPlanLog {

    /** 事件类型。 */
    public enum Kind {
        PERMISSION,
        PACKAGE,
        CONTAINER
    }

    /** 一条记录。 */
    public static final class Entry {
        /** 事件类型。 */
        @NonNull public final Kind kind;
        /** 对象：权限名 / 包名 / 容器。 */
        @NonNull public final String subject;
        /** 结果：成功 / 失败 / 已装过 / 拒绝… */
        @NonNull public final String result;
        /** 细节，失败原因之类。 */
        @NonNull public final String detail;
        /** 发生时间。 */
        public final long at;

        Entry(@NonNull Kind kind, @NonNull String subject, @NonNull String result,
              @NonNull String detail, long at) {
            this.kind = kind;
            this.subject = subject;
            this.result = result;
            this.detail = detail;
            this.at = at;
        }
    }

    private static final String FILE = "ox_plan_log.json";
    /** 最多留多少条。太多会拖慢读取，也没人翻那么久以前的。 */
    private static final int MAX_ENTRIES = 200;

    private OxPlanLog() {
    }

    /** 记一条。 */
    public static void append(@NonNull Context ctx, @NonNull Kind kind,
                              @NonNull String subject, @NonNull String result,
                              @NonNull String detail) {
        try {
            List<Entry> all = read(ctx);
            all.add(new Entry(kind, subject, result, detail, System.currentTimeMillis()));
            // 只留最近 MAX_ENTRIES 条。
            while (all.size() > MAX_ENTRIES) all.remove(0);
            write(ctx, all);
        } catch (Throwable t) {
            OxLog.w("OxPlanLog", "写记录失败", t);
        }
    }

    /** 读全部记录，新的在前。 */
    @NonNull
    public static List<Entry> read(@NonNull Context ctx) {
        List<Entry> out = new ArrayList<>();
        File f = new File(ctx.getFilesDir(), FILE);
        if (!f.exists()) return out;
        try {
            String raw = readText(f);
            JSONArray arr = new JSONArray(raw);
            for (int i = 0; i < arr.length(); i++) {
                JSONObject o = arr.optJSONObject(i);
                if (o == null) continue;
                Kind k;
                try {
                    k = Kind.valueOf(o.optString("kind", "PACKAGE"));
                } catch (Throwable t) {
                    k = Kind.PACKAGE;
                }
                out.add(new Entry(k,
                        o.optString("subject", ""),
                        o.optString("result", ""),
                        o.optString("detail", ""),
                        o.optLong("at", 0)));
            }
        } catch (Throwable t) {
            OxLog.ignorable("OxPlanLog", "读记录失败", t);
        }
        // 新的在前。
        java.util.Collections.reverse(out);
        return out;
    }

    /** 按类型筛选，新的在前。 */
    @NonNull
    public static List<Entry> read(@NonNull Context ctx, @NonNull Kind kind) {
        List<Entry> out = new ArrayList<>();
        for (Entry e : read(ctx)) {
            if (e.kind == kind) out.add(e);
        }
        return out;
    }

    /** 清空记录。 */
    public static void clear(@NonNull Context ctx) {
        try {
            new File(ctx.getFilesDir(), FILE).delete();
        } catch (Throwable t) {
            OxLog.ignorable("OxPlanLog", "清记录失败", t);
        }
    }

    /** 写回文件。 */
    private static void write(@NonNull Context ctx, @NonNull List<Entry> all) throws Exception {
        JSONArray arr = new JSONArray();
        for (Entry e : all) {
            JSONObject o = new JSONObject();
            o.put("kind", e.kind.name());
            o.put("subject", e.subject);
            o.put("result", e.result);
            o.put("detail", e.detail);
            o.put("at", e.at);
            arr.put(o);
        }
        File f = new File(ctx.getFilesDir(), FILE);
        File tmp = new File(ctx.getFilesDir(), FILE + ".tmp");
        try (java.io.FileWriter w = new java.io.FileWriter(tmp, false)) {
            w.write(arr.toString());
        }
        if (!tmp.renameTo(f)) {
            // rename 失败就直接覆盖写，至少不丢数据。
            try (java.io.FileWriter w = new java.io.FileWriter(f, false)) {
                w.write(arr.toString());
            }
            tmp.delete();
        }
    }

    /** 读文本。 */
    @NonNull
    private static String readText(@NonNull File f) throws java.io.IOException {
        StringBuilder sb = new StringBuilder();
        try (java.io.BufferedReader r = new java.io.BufferedReader(
                new java.io.InputStreamReader(new java.io.FileInputStream(f), "UTF-8"))) {
            String line;
            while ((line = r.readLine()) != null) sb.append(line);
        }
        return sb.toString();
    }

    /** 类型显示名。 */
    @NonNull
    public static String label(@NonNull Kind k) {
        switch (k) {
            case PERMISSION: return "权限";
            case CONTAINER: return "容器";
            case PACKAGE:
            default: return "组件";
        }
    }

    /** 时间格式化。 */
    @NonNull
    public static String formatTime(long at) {
        return new java.text.SimpleDateFormat("MM-dd HH:mm", java.util.Locale.getDefault())
                .format(new java.util.Date(at));
    }

    /** 最近一条，没有返回 null。 */
    @Nullable
    public static Entry latest(@NonNull Context ctx, @NonNull Kind kind) {
        List<Entry> list = read(ctx, kind);
        return list.isEmpty() ? null : list.get(0);
    }
}
