package org.telegram.ox.perf;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * P7-1：进程隔离——三类进程 + 插件崩溃恢复。
 *
 * <p><b>三类进程</b>：
 * <ol>
 *   <li>{@code main} —— 聊天主进程</li>
 *   <li>{@code terminal} —— 终端容器</li>
 *   <li>{@code plugin} —— 插件</li>
 * </ol>
 *
 * <p><b>插件通过 IPC 调用，不直接持有对象</b>：插件在独立进程里，
 * 主进程只持有 Binder 代理。插件崩了，主进程的代理失效，但主进程不崩。
 *
 * <p><b>崩溃恢复</b>：按快照重起并提示用户。快照记「插件 id + 上次状态 + 重起次数」。
 *
 * <p><b>为什么这些逻辑抽出来</b>：{@code Service} / {@code Binder} / AIDL 都是
 * Android 框架依赖，纯 JVM 测不了。这里管「进程表 + 崩溃计数 + 重起决策」。
 */
public final class OxProcessManager {

    private OxProcessManager() {}

    /** 进程类型：主进程。 */
    public static final String TYPE_MAIN = "main";
    /** 进程类型：终端容器。 */
    public static final String TYPE_TERMINAL = "terminal";
    /** 进程类型：插件。 */
    public static final String TYPE_PLUGIN = "plugin";
    /** 进程类型：聊天轮次（IPC 之外的「轮次级」隔离单元）。 */
    public static final String TYPE_CHAT = "chat";

    /** 三类进程。 */
    @NonNull
    public static final List<String> TYPES = Collections.unmodifiableList(
            java.util.Arrays.asList(TYPE_MAIN, TYPE_TERMINAL, TYPE_PLUGIN, TYPE_CHAT));

    /** 插件最多重起几次。 */
    public static final int MAX_PLUGIN_RESTART = 3;

    /** 重起退避（毫秒）。 */
    public static final long RESTART_BACKOFF_MS = 500L;

    /** 进程状态：运行中。 */
    public static final String STATE_RUNNING = "running";
    /** 进程状态：已停止。 */
    public static final String STATE_STOPPED = "stopped";
    /** 进程状态：崩溃。 */
    public static final String STATE_CRASHED = "crashed";
    /** 进程状态：重起中。 */
    public static final String STATE_RESTARTING = "restarting";
    /** 进程状态：放弃重起。 */
    public static final String STATE_GIVEN_UP = "given_up";

    /** 一个进程条目。 */
    public static final class Entry {
        @NonNull public final String processId;
        @NonNull public final String type;
        @NonNull public String state = STATE_STOPPED;
        /** 崩溃次数。 */
        public int crashCount;
        /** 重起次数。 */
        public int restartCount;
        /** 上次重起时间。 */
        public long lastRestartAt;
        /** 快照（插件重起时用来恢复）。 */
        @NonNull public String snapshot = "";
        /** 崩溃原因。 */
        @NonNull public String lastError = "";

        public Entry(@NonNull String processId, @NonNull String type) {
            this.processId = processId;
            this.type = TYPES.contains(type) ? type : TYPE_PLUGIN;
        }

        /** 是插件吗。 */
        public boolean isPlugin() {
            return TYPE_PLUGIN.equals(type);
        }

        /** 还能重起吗。 */
        public boolean canRestart() {
            return restartCount < MAX_PLUGIN_RESTART;
        }

        /** 已放弃自动重起吗。 */
        public boolean givenUp() {
            return STATE_GIVEN_UP.equals(state);
        }

        /** R13：一次成功运行后恢复健康——重起计数清零，崩溃次数保留用于诊断。 */
        public void markHealthy() {
            state = STATE_RUNNING;
            restartCount = 0;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("process_id", processId);
                o.put("type", type);
                o.put("state", state);
                o.put("crash_count", crashCount);
                o.put("restart_count", restartCount);
                o.put("last_restart_at", lastRestartAt);
                o.put("snapshot", snapshot);
                o.put("last_error", lastError);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    /** 崩溃事件。 */
    public static final class CrashEvent {
        @NonNull public final String processId;
        @NonNull public final String type;
        @NonNull public final String error;
        public final long at;
        /** 主进程受影响了吗。 */
        public final boolean mainAffected;
        /** 会重起吗。 */
        public final boolean willRestart;
        @NonNull public final String userMessage;

        CrashEvent(@NonNull String processId, @NonNull String type,
                   @NonNull String error, long at, boolean mainAffected,
                   boolean willRestart, @NonNull String userMessage) {
            this.processId = processId;
            this.type = type;
            this.error = error;
            this.at = at;
            this.mainAffected = mainAffected;
            this.willRestart = willRestart;
            this.userMessage = userMessage;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("process_id", processId);
                o.put("type", type);
                o.put("error", error);
                o.put("at", at);
                o.put("main_affected", mainAffected);
                o.put("will_restart", willRestart);
                o.put("user_message", userMessage);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @NonNull
        @Override
        public String toString() {
            return processId + "(" + type + ") 崩溃：" + error
                    + (willRestart ? " → 将重起" : " → 放弃")
                    + (mainAffected ? " [主进程受影响]" : " [主进程未受影响]");
        }
    }

    /** 进程表。 */
    public static final class Registry {
        @NonNull private final Map<String, Entry> entries = new LinkedHashMap<>();

        /** 注册一个进程。 */
        public void register(@NonNull String processId, @NonNull String type) {
            entries.computeIfAbsent(processId, k -> new Entry(k, type));
        }

        /** 取一个。 */
        @Nullable
        public Entry get(@Nullable String processId) {
            return processId == null ? null : entries.get(processId);
        }

        /** 按类型列。 */
        @NonNull
        public List<Entry> byType(@NonNull String type) {
            List<Entry> out = new ArrayList<>();
            for (Entry e : entries.values()) {
                if (e.type.equals(type)) out.add(e);
            }
            return out;
        }

        /** 全部。 */
        @NonNull
        public List<Entry> all() {
            return Collections.unmodifiableList(new ArrayList<>(entries.values()));
        }

        /** 进程数。 */
        public int size() {
            return entries.size();
        }

        /** 标记运行中。 */
        public void markRunning(@NonNull String processId) {
            Entry e = entries.get(processId);
            if (e != null) e.state = STATE_RUNNING;
        }

        /** 标记停止。 */
        public void markStopped(@NonNull String processId) {
            Entry e = entries.get(processId);
            if (e != null) e.state = STATE_STOPPED;
        }

        /**
         * 处理一次崩溃。
         *
         * <p>P7-1 核心：<b>插件崩溃不拖垮主进程</b>。
         *
         * @param processId 崩溃的进程
         * @param error     错误
         * @param nowMs     当前时间
         * @return 崩溃事件
         */
        @NonNull
        public CrashEvent onCrash(@NonNull String processId,
                                  @NonNull String error,
                                  long nowMs) {
            Entry e = entries.get(processId);
            if (e == null) {
                return new CrashEvent(processId, "unknown", error, nowMs,
                        false, false, "未知进程崩溃");
            }
            e.crashCount++;
            e.lastError = error;
            e.state = STATE_CRASHED;

            // 主进程崩溃 → 整个应用挂了，没法「不拖垮」
            if (TYPE_MAIN.equals(e.type)) {
                return new CrashEvent(processId, e.type, error, nowMs,
                        true, false, "主进程崩溃，应用需要重启");
            }

            // 终端容器崩溃 → 主进程不受影响；与插件同一上限，避免坏 Shell/坏容器无限重连
            if (TYPE_TERMINAL.equals(e.type)) {
                if (!e.canRestart()) {
                    e.state = STATE_GIVEN_UP;
                    return new CrashEvent(processId, e.type, error, nowMs,
                            false, false,
                            "终端连续崩溃 " + e.crashCount + " 次，已停止自动重连");
                }
                e.state = STATE_RESTARTING;
                e.restartCount++;
                e.lastRestartAt = nowMs;
                return new CrashEvent(processId, e.type, error, nowMs,
                        false, true, "终端容器已崩溃，正在重起");
            }

            // 聊天轮次失败 → 只计数与提示，不自动重跑（是否重试由用户决定），历史不丢
            if (TYPE_CHAT.equals(e.type)) {
                return new CrashEvent(processId, e.type, error, nowMs,
                        false, false, "本轮请求失败，历史已保留，可手动重试");
            }

            // 插件崩溃 → 主进程不受影响，按快照重起
            if (e.canRestart()) {
                e.state = STATE_RESTARTING;
                e.restartCount++;
                e.lastRestartAt = nowMs;
                return new CrashEvent(processId, e.type, error, nowMs,
                        false, true,
                        "插件「" + processId + "」崩溃，已按快照重起（第 "
                                + e.restartCount + " 次）");
            }
            // 超过重起上限 → 放弃
            e.state = STATE_GIVEN_UP;
            return new CrashEvent(processId, e.type, error, nowMs,
                    false, false,
                    "插件「" + processId + "」连续崩溃 " + e.crashCount
                            + " 次，已停止重起");
        }

        /** 保存插件快照。 */
        public void saveSnapshot(@NonNull String processId, @NonNull String snapshot) {
            Entry e = entries.get(processId);
            if (e != null) e.snapshot = snapshot;
        }

        /** 取插件快照。 */
        @NonNull
        public String snapshotOf(@Nullable String processId) {
            Entry e = entries.get(processId);
            return e == null ? "" : e.snapshot;
        }

        /** R13：成功运行一次 → 恢复健康（重起计数清零）。 */
        public void markHealthy(@NonNull String processId) {
            Entry e = entries.get(processId);
            if (e != null) e.markHealthy();
        }

        /** 清空重起计数（用户手动重起时）。 */
        public void resetRestartCount(@NonNull String processId) {
            Entry e = entries.get(processId);
            if (e != null) {
                e.restartCount = 0;
                e.crashCount = 0;
                e.state = STATE_STOPPED;
            }
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                org.json.JSONArray arr = new org.json.JSONArray();
                for (Entry e : entries.values()) arr.put(e.toJson());
                o.put("processes", arr);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    /** 新建进程表。 */
    @NonNull
    public static Registry newRegistry() {
        return new Registry();
    }

    /** R13：从持久化 JSON 恢复进程表（计数与放弃状态跨进程存活）。 */
    @NonNull
    public static Registry fromJson(@Nullable JSONObject o) {
        Registry reg = new Registry();
        if (o == null) return reg;
        org.json.JSONArray arr = o.optJSONArray("processes");
        if (arr == null) return reg;
        for (int i = 0; i < arr.length(); i++) {
            JSONObject item = arr.optJSONObject(i);
            if (item == null) continue;
            String id = item.optString("process_id", "");
            if (id.isEmpty()) continue;
            Entry e = new Entry(id, item.optString("type", TYPE_PLUGIN));
            e.state = item.optString("state", STATE_STOPPED);
            e.crashCount = item.optInt("crash_count", 0);
            e.restartCount = item.optInt("restart_count", 0);
            e.lastRestartAt = item.optLong("last_restart_at", 0L);
            e.snapshot = item.optString("snapshot", "");
            e.lastError = item.optString("last_error", "");
            reg.entries.put(id, e);
        }
        return reg;
    }

    /**
     * 插件该走 IPC 吗（而不是直接持有对象）。
     *
     * <p>P7-1：插件通过 IPC（Binder/AIDL）调用，不直接持有对象。
     * 这个方法是<b>设计约束的断言</b>——所有插件调用都必须经过它。
     */
    public static boolean requiresIpc(@Nullable String type) {
        return TYPE_PLUGIN.equals(type);
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return String.format(Locale.US,
                "插件运行在独立进程，通过 IPC 调用，主进程不直接持有插件对象。"
                        + "插件崩溃不会拖垮主进程，会按快照重起并提示你（最多 %d 次）。",
                MAX_PLUGIN_RESTART);
    }
}
