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

    /** 记忆条数。 */
    public static int memoryCount(@NonNull Context ctx) {
        try {
            String agentId = firstAgentId();
            if (agentId == null) return 0;
            File f = new File(OxAgentStore.workspaceDir(agentId), "memory.json");
            if (!f.exists()) return 0;
            JSONArray arr = new JSONArray(readFile(f));
            return arr.length();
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
            File f = new File(OxAgentStore.workspaceDir(agentId), "memory.json");
            if (!f.exists()) return "";
            JSONArray arr = new JSONArray(readFile(f));
            if (arr.length() == 0) return "";
            JSONObject o = arr.optJSONObject(arr.length() - 1);
            if (o == null) return "";
            String text = o.optString("text", o.optString("content", ""));
            return text.length() > 24 ? text.substring(0, 24) + "…" : text;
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
