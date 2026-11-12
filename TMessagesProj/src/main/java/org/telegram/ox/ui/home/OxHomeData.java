package org.telegram.ox.ui.home;

import android.content.Context;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.ox.OxAgent;
import org.telegram.ox.OxAgentStore;
import org.telegram.ox.OxLog;
import org.telegram.ox.OxMode;

import java.io.File;
import java.io.FileInputStream;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Locale;

/**
 * 主页卡片的真实数据。
 *
 * <p>为什么要有这个类：{@code OxHomeView.defaultCards()} 原来全是硬编码假数据
 * （「3 未读 · 最近与Puppy」「348 条」「232 天 · 从 2026-03-14 起」
 * 「18° 多云 · 湿度 62%」「Serene Station」「写给你的第 12 封」）。
 * 用户刚装完一条数据都没有，却显示得像用了半年。
 *
 * <p>这里全部从真实来源读。读不到就显示「还没有」或「0」，不编。
 */
public final class OxHomeData {

    private OxHomeData() {
    }

    // ══════════════════════════════════════════════════════
    // 消息
    // ══════════════════════════════════════════════════════

    /** 未读消息数。没有未读返回 0。 */
    public static int unreadCount(@NonNull Context ctx) {
        // 当前版本没有未读计数（消息一进来就标记已读），返回 0
        return 0;
    }

    /** 当前活跃对话 Agent 名（Q1=A / LIVE01：与首页胶囊及点击进入的聊天对象严格同源）。 */
    @NonNull
    public static String lastChatAgent(@NonNull Context ctx) {
        try {
            OxAgent active = OxAgentStore.resolveActiveAgent();
            if (active != null && active.name != null && !active.name.isEmpty()) {
                return active.name;
            }
        } catch (Throwable t) {
            OxLog.w("OxHomeData", "读 agent 失败", t);
        }
        return "";
    }

    /** 当前活跃对话 Agent 是否已有真实对话记录（U13：新装无消息时不伪造「最近与…」）。 */
    public static boolean hasActiveChatHistory(@NonNull Context ctx) {
        try {
            OxAgent active = OxAgentStore.resolveActiveAgent();
            return active != null && OxAgentStore.hasChatHistory(active.id);
        } catch (Throwable t) {
            return false;
        }
    }

    // ══════════════════════════════════════════════════════
    // 记忆
    // ══════════════════════════════════════════════════════

    /** 记忆条数（M5.1 / R01：读取当前活跃 Agent 的真实 L2/L3 有效记忆数，修复原先读不存在的 memory.json）。 */
    public static int memoryCount(@NonNull Context ctx) {
        try {
            String agentId = firstAgentId();
            if (agentId == null) return 0;
            return org.telegram.ox.memory.OxMemoryLayers.countActiveNotes(agentId);
        } catch (Throwable t) {
            OxLog.w("OxHomeData", "读记忆失败", t);
            return 0;
        }
    }

    /** 最新一条记忆摘要。没有返回空串。 */
    @NonNull
    public static String latestMemory(@NonNull Context ctx) {
        try {
            String agentId = firstAgentId();
            if (agentId == null) return "";
            return org.telegram.ox.memory.OxMemoryLayers.latestNotePreview(agentId, 24);
        } catch (Throwable t) {
            return "";
        }
    }

    // ══════════════════════════════════════════════════════
    // 设定文件
    // ══════════════════════════════════════════════════════

    /** 工作区文件数。 */
    public static int fileCount(@NonNull Context ctx) {
        try {
            String agentId = firstAgentId();
            if (agentId == null) return 0;
            File dir = OxAgentStore.workspaceDir(agentId);
            File[] all = dir.listFiles();
            if (all == null) return 0;
            int n = 0;
            for (File f : all) if (f.isFile()) n++;
            return n;
        } catch (Throwable t) {
            return 0;
        }
    }

    /** 工作区前两个文件名。没有返回空串。 */
    @NonNull
    public static String fileNames(@NonNull Context ctx) {
        try {
            String agentId = firstAgentId();
            if (agentId == null) return "";
            File dir = OxAgentStore.workspaceDir(agentId);
            File[] all = dir.listFiles();
            if (all == null) return "";
            List<String> names = new ArrayList<>();
            for (File f : all) {
                if (f.isFile()) names.add(f.getName());
                if (names.size() >= 2) break;
            }
            return String.join("\n", names);
        } catch (Throwable t) {
            return "";
        }
    }

    // ══════════════════════════════════════════════════════
    // 列表卡片（待办 / 便签 / 日记 / 纪念日 / 这周 / 信件）
    // ══════════════════════════════════════════════════════

    /** 某类卡片的条目数。 */
    public static int listCount(@NonNull Context ctx, @NonNull String kind) {
        try {
            File f = new File(ctx.getFilesDir(), "oxcards/" + kind + ".json");
            if (!f.exists()) return 0;
            return new JSONArray(readFile(f)).length();
        } catch (Throwable t) {
            return 0;
        }
    }

    /** 某类卡片的前两条标题。 */
    @NonNull
    public static String listTitles(@NonNull Context ctx, @NonNull String kind) {
        try {
            File f = new File(ctx.getFilesDir(), "oxcards/" + kind + ".json");
            if (!f.exists()) return "";
            JSONArray arr = new JSONArray(readFile(f));
            List<String> out = new ArrayList<>();
            for (int i = 0; i < Math.min(2, arr.length()); i++) {
                JSONObject o = arr.optJSONObject(i);
                if (o != null) {
                    String t = o.optString("t", "");
                    if (!t.isEmpty()) out.add(t);
                }
            }
            return String.join("\n", out);
        } catch (Throwable t) {
            return "";
        }
    }

    /** 某类卡片第一条的完整内容（日记用）。 */
    @NonNull
    public static String listFirstBody(@NonNull Context ctx, @NonNull String kind) {
        try {
            File f = new File(ctx.getFilesDir(), "oxcards/" + kind + ".json");
            if (!f.exists()) return "";
            JSONArray arr = new JSONArray(readFile(f));
            if (arr.length() == 0) return "";
            JSONObject o = arr.optJSONObject(0);
            if (o == null) return "";
            String t = o.optString("t", "");
            return t.length() > 40 ? t.substring(0, 40) + "…" : t;
        } catch (Throwable t) {
            return "";
        }
    }

    // ══════════════════════════════════════════════════════
    // 首页检索（M3.4）
    // ══════════════════════════════════════════════════════

    /** 首页可检索的生活模块。顺序即筛选条顺序。 */
    @NonNull
    public static final String[] SEARCH_KINDS = {
            "todo", "notes", "diary", "letter", "anniversary", "week",
    };

    /** 一条检索结果。 */
    public static final class Hit {
        @NonNull public final String kind;
        @NonNull public final String label;
        @NonNull public final String title;
        @NonNull public final String body;
        public final boolean done;

        Hit(@NonNull String kind, @NonNull String label, @NonNull String title,
            @NonNull String body, boolean done) {
            this.kind = kind;
            this.label = label;
            this.title = title;
            this.body = body;
            this.done = done;
        }
    }

    /** 模块 id 的中文名。 */
    @NonNull
    public static String kindLabel(@NonNull String kind) {
        switch (kind) {
            case "notes": return "便签";
            case "diary": return "日记";
            case "anniversary": return "纪念日";
            case "week": return "这周";
            case "letter": return "信件";
            case "todo": default: return "待办";
        }
    }

    /**
     * 在生活模块里按关键词检索标题与正文。
     *
     * <p>只读：直接扫 {@code oxcards/<kind>.json}，不改任何数据。
     * 空关键词返回空列表（由界面显示「输入关键词」提示，而不是把所有记录列出来）。
     *
     * @param kinds 限定模块；null 表示全部。空集合同样表示全部。
     */
    @NonNull
    public static List<Hit> search(@NonNull Context ctx, @Nullable String query,
                                   @Nullable java.util.Set<String> kinds) {
        String q = query == null ? "" : query.trim().toLowerCase(java.util.Locale.ROOT);
        List<Hit> out = new ArrayList<>();
        if (q.isEmpty()) return out;
        for (String kind : SEARCH_KINDS) {
            if (kinds != null && !kinds.isEmpty() && !kinds.contains(kind)) continue;
            try {
                File f = new File(ctx.getFilesDir(), "oxcards/" + kind + ".json");
                if (!f.exists()) continue;
                String json = readFile(f);
                for (Hit hit : match(json, kind, kindLabel(kind), q)) {
                    if (out.size() >= 200) break;
                    out.add(hit);
                }
            } catch (Throwable t) {
                OxLog.w("OxHomeData", "检索失败：" + kind, t);
            }
        }
        return out;
    }

    /**
     * 纯函数版匹配：从一类模块的 JSON 数组里挑出命中项。
     *
     * <p>抽出来是为了单测能直接喂 JSON，不依赖 Context/文件系统。
     *
     * @param json   {@code oxcards/<kind>.json} 的内容
     * @param query  已 trim + 小写的关键词；空串返回空列表
     * @return 最多 200 条，按文件内顺序
     */
    @NonNull
    static List<Hit> match(@Nullable String json, @NonNull String kind,
                           @NonNull String label, @Nullable String query) {
        List<Hit> out = new ArrayList<>();
        String q = query == null ? "" : query.trim().toLowerCase(java.util.Locale.ROOT);
        if (json == null || json.isEmpty() || q.isEmpty()) return out;
        try {
            JSONArray arr = new JSONArray(json);
            for (int i = 0; i < arr.length() && out.size() < 200; i++) {
                JSONObject o = arr.optJSONObject(i);
                if (o == null) continue;
                if (o.optBoolean("ar", false)) continue;
                String title = o.optString("t", "");
                String body = o.optString("s", "");
                String hay = (title + "\n" + body).toLowerCase(java.util.Locale.ROOT);
                if (!hay.contains(q)) continue;
                out.add(new Hit(kind, label, title, body, o.optBoolean("d", false)));
            }
        } catch (Throwable ignored) {
            // 解析失败按「这一类没有命中」处理：搜索是只读旁路，不能因为
            // 某一类文件损坏就让整个检索抛错。日志由调用方（文件读取层）记录。
        }
        return out;
    }

    // ══════════════════════════════════════════════════════
    // 在一起
    // ══════════════════════════════════════════════════════

    /** 在一起的天数。没设起始日返回 0。 */
    public static int togetherDays(@NonNull Context ctx) {
        try {
            String start = ctx.getSharedPreferences("ox_together", Context.MODE_PRIVATE)
                    .getString("start_date", "");
            if (start == null || start.isEmpty()) return 0;
            SimpleDateFormat f = new SimpleDateFormat("yyyy-MM-dd", Locale.US);
            Date d = f.parse(start);
            if (d == null) return 0;
            long ms = System.currentTimeMillis() - d.getTime();
            return (int) Math.max(0, ms / (1000L * 60 * 60 * 24));
        } catch (Throwable t) {
            return 0;
        }
    }

    /** 在一起的起始日。没设返回空串。 */
    @NonNull
    public static String togetherStart(@NonNull Context ctx) {
        return ctx.getSharedPreferences("ox_together", Context.MODE_PRIVATE)
                .getString("start_date", "");
    }

    // ══════════════════════════════════════════════════════
    // 天气
    // ══════════════════════════════════════════════════════

    /** 天气是否已配置（Q9=A：兼容免 Key 的 Open-Meteo 已选城市/缓存及 weather_api_key）。 */
    public static boolean weatherConfigured(@NonNull Context ctx) {
        android.content.SharedPreferences sp =
                ctx.getSharedPreferences("ox_weather", Context.MODE_PRIVATE);
        String city = sp.getString("city", "");
        if (city != null && !city.trim().isEmpty()) return true;
        String key = sp.getString("weather_api_key", sp.getString("api_key", ""));
        return key != null && !key.trim().isEmpty();
    }

    // ══════════════════════════════════════════════════════
    // 拍立得
    // ══════════════════════════════════════════════════════

    /** 照片数。 */
    public static int photoCount(@NonNull Context ctx) {
        File dir = new File(ctx.getFilesDir(), "oxphotos");
        File[] all = dir.listFiles();
        if (all == null) return 0;
        int n = 0;
        for (File f : all) if (f.isFile() && f.getName().endsWith(".jpg")) n++;
        return n;
    }

    // ══════════════════════════════════════════════════════
    // 工具
    // ══════════════════════════════════════════════════════

    @Nullable
    private static String firstAgentId() {
        try {
            OxAgent active = OxAgentStore.resolveActiveAgent();
            if (active != null) return active.id;
            List<OxAgent> all = OxAgentStore.listAgents();
            if (all == null || all.isEmpty()) return null;
            return all.get(0).id;
        } catch (Throwable t) {
            return null;
        }
    }

    @NonNull
    private static String readFile(@NonNull File f) throws Exception {
        byte[] buf = new byte[(int) f.length()];
        FileInputStream in = new FileInputStream(f);
        int off = 0;
        while (off < buf.length) {
            int r = in.read(buf, off, buf.length - off);
            if (r < 0) break;
            off += r;
        }
        in.close();
        return new String(buf, 0, off, "UTF-8");
    }
}
