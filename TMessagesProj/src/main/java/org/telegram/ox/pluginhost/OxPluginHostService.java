package org.telegram.ox.pluginhost;

import android.app.Service;
import android.content.Intent;
import android.os.Bundle;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.IBinder;
import android.os.Message;
import android.os.Messenger;
import android.os.RemoteException;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.ox.OxLog;
import org.telegram.ox.prompt.plugins.OxRoleplayPlugin;
import org.telegram.ox.prompt.plugins.OxSafetyPlugin;
import org.telegram.ox.prompt.plugins.OxStylePlugin;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * R13：插件宿主进程（{@code :plugin}）。
 *
 * <p><b>为什么拆进程</b>：插件之前和聊天跑在同一个进程里，插件代码一崩就是整个应用崩。
 * 拆出去以后，插件抛异常/被杀只会终止 {@code :plugin}，主进程收到 binder 死亡后
 * 记一次崩溃、按上限重试，聊天本身不受影响。
 *
 * <p><b>协议</b>（Messenger，无需 AIDL）：
 * <pre>
 * 请求 {request_id, agent_id, plugins_json:[{id,strength}]}
 * 回复 {request_id, ok, text, error}
 * </pre>
 * 插件配置随请求传入，宿主进程不读主进程的数据库/SharedPreferences
 * （多进程读 SQLite 会锁竞争，prefs 也会读到各自缓存的旧值）。
 *
 * <p><b>快照</b>：请求本身就是恢复所需的最小快照；主进程在调用前把它写进进程表，
 * 崩了以后仍然知道「上次在跑哪些插件、什么强度」。
 */
public final class OxPluginHostService extends Service {

    /** 请求：构建风格插件注入文本。 */
    public static final int MSG_BUILD_STYLE = 1;
    /** 请求：构建设置类（safety）注入文本。 */
    public static final int MSG_BUILD_SAFETY = 2;
    /** 请求：构建角色扮演类注入文本。 */
    public static final int MSG_BUILD_ROLEPLAY = 3;

    /** Bundle key：请求 id。 */
    public static final String KEY_REQUEST_ID = "request_id";
    /** Bundle key：Agent id（仅诊断用）。 */
    public static final String KEY_AGENT_ID = "agent_id";
    /** Bundle key：启用插件 JSON。 */
    public static final String KEY_PLUGINS = "plugins";
    /** Bundle key：结果状态。 */
    public static final String KEY_OK = "ok";
    /** Bundle key：结果文本。 */
    public static final String KEY_TEXT = "text";
    /** Bundle key：错误信息。 */
    public static final String KEY_ERROR = "error";

    /** 插件代码可能慢，放后台串行执行，避免阻塞 binder 线程（5 秒 ANR 线）。 */
    @Nullable private HandlerThread worker;
    @Nullable private Handler workerHandler;

    private final Messenger inbox = new Messenger(new Handler(msg -> {
        if (msg.replyTo == null || !isBuildRequest(msg.what)) return false;
        final int kind = msg.what;
        final Messenger replyTo = msg.replyTo;
        final Bundle args = msg.getData();
        final String requestId = args.getString(KEY_REQUEST_ID, "");
        final String agentId = args.getString(KEY_AGENT_ID, "");
        final String plugins = args.getString(KEY_PLUGINS, "");
        Handler h = workerHandler;
        if (h == null) {
            reply(replyTo, requestId, false, "", "宿主线程未就绪");
            return true;
        }
        h.post(() -> {
            String text = "";
            String error = "";
            boolean ok = false;
            try {
                text = build(kind, plugins);
                ok = true;
            } catch (Throwable failure) {
                error = failure.getClass().getSimpleName() + ": " + failure.getMessage();
                OxLog.w("OxPluginHost", "插件注入失败 " + agentId, failure);
            }
            reply(replyTo, requestId, ok, text, error);
        });
        return true;
    }));

    @Override
    public void onCreate() {
        super.onCreate();
        worker = new HandlerThread("ox-plugin-host");
        worker.start();
        workerHandler = new Handler(worker.getLooper());
    }

    @Nullable
    @Override
    public IBinder onBind(Intent intent) {
        return inbox.getBinder();
    }

    @Override
    public void onDestroy() {
        if (worker != null) worker.quitSafely();
        worker = null;
        workerHandler = null;
        super.onDestroy();
    }

    private static void reply(@NonNull Messenger to, @NonNull String requestId,
                              boolean ok, @NonNull String text, @NonNull String error) {
        Message reply = Message.obtain();
        reply.what = MSG_BUILD_STYLE;
        Bundle data = new Bundle();
        data.putString(KEY_REQUEST_ID, requestId);
        data.putBoolean(KEY_OK, ok);
        data.putString(KEY_TEXT, text);
        data.putString(KEY_ERROR, error);
        reply.setData(data);
        try {
            to.send(reply);
        } catch (RemoteException ignored) {
            // 主进程已经走了，结果没人要
        }
    }

    /** 这是不是一条构建请求。 */
    public static boolean isBuildRequest(int what) {
        return what == MSG_BUILD_STYLE || what == MSG_BUILD_SAFETY || what == MSG_BUILD_ROLEPLAY;
    }

    /**
     * 按 kind 构建注入文本。
     *
     * <p>三类共用一条协议：请求体都是 JSON，宿主只做纯字符串构建，
     * 不读主进程的数据库/prefs。
     */
    @NonNull
    public static String build(int kind, @NonNull String payload) {
        switch (kind) {
            case MSG_BUILD_SAFETY:
                return OxSafetyPlugin.buildInjection(OxSafetyPlugin.Switches.fromJson(json(payload)));
            case MSG_BUILD_ROLEPLAY:
                return buildRoleplay(payload);
            case MSG_BUILD_STYLE:
            default:
                return OxStylePlugin.buildInjection(parse(payload));
        }
    }

    /** 角色扮演：0/1/2 个实例都支持；两个同时开启时取更严格的那套。 */
    @NonNull
    private static String buildRoleplay(@NonNull String payload) {
        JSONArray arr = jsonArray(payload);
        OxRoleplayPlugin.Instance first = null;
        OxRoleplayPlugin.Instance second = null;
        for (int i = 0; i < arr.length(); i++) {
            JSONObject item = arr.optJSONObject(i);
            if (item == null) continue;
            OxRoleplayPlugin.Instance instance = OxRoleplayPlugin.fromJson(item);
            if (!instance.enabled) continue;
            if (first == null) first = instance;
            else if (second == null) second = instance;
        }
        if (first == null) return "";
        if (second == null) return first.buildInjection();
        return OxRoleplayPlugin.buildMergedInjection(first, second);
    }

    @Nullable
    private static JSONObject json(@NonNull String text) {
        try {
            return new JSONObject(text);
        } catch (Throwable ignored) {
            return null;
        }
    }

    @NonNull
    private static JSONArray jsonArray(@NonNull String text) {
        try {
            return new JSONArray(text);
        } catch (Throwable ignored) {
            return new JSONArray();
        }
    }

    /** 解析请求里的插件列表；坏数据按空处理（由调用方给 ok=false 以外的语义）。 */
    @NonNull
    public static Map<String, String> parse(@NonNull String json) {
        Map<String, String> out = new LinkedHashMap<>();
        try {
            JSONArray arr = new JSONArray(json);
            for (int i = 0; i < arr.length(); i++) {
                JSONObject item = arr.optJSONObject(i);
                if (item == null) continue;
                String id = item.optString("id", "");
                if (id.isEmpty()) continue;
                out.put(id, item.optString("strength", "medium"));
            }
        } catch (Throwable ignored) {
            // 空表即可
        }
        return out;
    }
}
