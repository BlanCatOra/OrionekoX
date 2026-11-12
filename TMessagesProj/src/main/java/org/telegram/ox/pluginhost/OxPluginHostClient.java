package org.telegram.ox.pluginhost;

import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.ServiceConnection;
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

import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;

/**
 * R13：插件宿主的客户端（主进程侧）。
 *
 * <p>每次调用绑定 {@code :plugin} 进程、发一条请求、等回复、解绑：
 * <ul>
 *   <li>正常：返回注入文本；</li>
 *   <li>宿主崩溃（binder 死亡 / 服务断开）：{@code hostCrashed=true}，调用方据此记一次崩溃并跳过本轮；</li>
 *   <li>绑不上（进程达到上限、被系统限制）：{@code unreachable=true}，调用方可以退回进程内实现，保证聊天不丢功能。</li>
 * </ul>
 *
 * <p>超时默认 {@link #DEFAULT_TIMEOUT_MS}；插件是纯字符串构建，800ms 足够，
 * 超时按「不可达」处理而不是卡住聊天。
 */
public final class OxPluginHostClient {

    private OxPluginHostClient() {}

    /** 默认等待上限（毫秒）。 */
    public static final long DEFAULT_TIMEOUT_MS = 800L;

    /** 调用结果。 */
    public static final class Result {
        public final boolean ok;
        @NonNull public final String text;
        @NonNull public final String error;
        /** 宿主进程崩溃/断开（需要计入崩溃次数）。 */
        public final boolean hostCrashed;
        /** 绑定失败或超时（宿主不可达，可回退进程内）。 */
        public final boolean unreachable;

        Result(boolean ok, @NonNull String text, @NonNull String error,
               boolean hostCrashed, boolean unreachable) {
            this.ok = ok;
            this.text = text;
            this.error = error;
            this.hostCrashed = hostCrashed;
            this.unreachable = unreachable;
        }

        @NonNull
        @Override
        public String toString() {
            return (ok ? "ok" : "fail")
                    + (hostCrashed ? " [host crashed]" : unreachable ? " [unreachable]" : "")
                    + (error.isEmpty() ? "" : " " + error);
        }
    }

    @Nullable private static HandlerThread clientThread;
    @Nullable private static Handler clientHandler;

    private static synchronized Handler handler() {
        if (clientHandler == null) {
            HandlerThread thread = new HandlerThread("ox-plugin-client");
            thread.start();
            clientThread = thread;
            clientHandler = new Handler(thread.getLooper());
        }
        return clientHandler;
    }

    /** 把启用插件编码成请求 JSON。 */
    @NonNull
    public static String encodePlugins(@Nullable Map<String, String> enabled) {
        JSONArray arr = new JSONArray();
        if (enabled != null) {
            for (Map.Entry<String, String> e : new LinkedHashMap<>(enabled).entrySet()) {
                try {
                    arr.put(new JSONObject().put("id", e.getKey())
                            .put("strength", e.getValue() == null ? "medium" : e.getValue()));
                } catch (Throwable ignored) {
                    // key 都是常量
                }
            }
        }
        return arr.toString();
    }

    /** 单块注入文本的长度上限（超出截断并标注）。 */
    public static final int MAX_INJECTION_CHARS = 6000;

    /** 插件文本块的定界符；插件输出里出现同样的标记会被转义，避免提前闭合。 */
    public static final String BLOCK_OPEN_PREFIX = "\u27e6ox-plugin:";
    public static final String BLOCK_CLOSE = "\u27e6/ox-plugin\u27e7";

    /**
     * 把插件输出包成「不可信参考块」。
     *
     * <p>插件文本（尤其角色扮演字段）来自用户配置，不能当成系统指令。
     * 用定界符包起来，并在聊天侧配一句说明：只能当写作参考。
     */
    @NonNull
    public static String wrapUntrusted(@NonNull String kind, @NonNull String text) {
        return BLOCK_OPEN_PREFIX + kind + "\u27e7\n" + text + "\n" + BLOCK_CLOSE;
    }

    /**
     * 净化插件输出：去 NUL/控制字符、转义定界符、限制长度。
     *
     * <p>这是主进程侧的信任边界——宿主进程返回什么都按不可信处理。
     */
    @NonNull
    public static String sanitize(@Nullable String raw) {
        if (raw == null || raw.isEmpty()) return "";
        StringBuilder out = new StringBuilder(Math.min(raw.length(), MAX_INJECTION_CHARS) + 32);
        for (int i = 0; i < raw.length() && out.length() < MAX_INJECTION_CHARS; i++) {
            char c = raw.charAt(i);
            if (c == 0) continue;
            if (c < 0x20 && c != '\n' && c != '\t' && c != '\r') continue;
            if (c == '\u2028' || c == '\u2029') {
                out.append('\n');
                continue;
            }
            out.append(c);
        }
        String text = out.toString()
                .replace("\u27e6ox-plugin", "\uff3box-plugin")
                .replace("\u27e6/ox-plugin", "\uff3b/ox-plugin");
        if (raw.length() > MAX_INJECTION_CHARS) {
            text = text + "\n…（插件输出过长，已截断）";
        }
        return text;
    }

    /** 同步调用宿主；阻塞到超时为止（调用方应在 IO 线程）。 */
    @NonNull
    public static Result buildStyleInjection(@NonNull Context context,
                                             @NonNull String agentId,
                                             @NonNull Map<String, String> enabled,
                                             long timeoutMs) {
        return build(context, agentId, OxPluginHostService.MSG_BUILD_STYLE,
                encodePlugins(enabled), timeoutMs);
    }

    /** 设置类（safety）：payload 是 switch 的 JSON。 */
    @NonNull
    public static Result buildSafetyInjection(@NonNull Context context,
                                              @NonNull String agentId,
                                              @NonNull String switchesJson,
                                              long timeoutMs) {
        return build(context, agentId, OxPluginHostService.MSG_BUILD_SAFETY,
                switchesJson, timeoutMs);
    }

    /** 角色扮演：payload 是实例 JSON 数组（0–2 个）。 */
    @NonNull
    public static Result buildRoleplayInjection(@NonNull Context context,
                                                @NonNull String agentId,
                                                @NonNull String instancesJson,
                                                long timeoutMs) {
        return build(context, agentId, OxPluginHostService.MSG_BUILD_ROLEPLAY,
                instancesJson, timeoutMs);
    }

    /** 通用构建调用；所有文本都在返回前过 {@link #sanitize(String)}。 */
    @NonNull
    public static Result build(@NonNull Context context,
                               @NonNull String agentId,
                               int kind,
                               @NonNull String payloadJson,
                               long timeoutMs) {
        final String pluginsJson = payloadJson;
        final CountDownLatch done = new CountDownLatch(1);
        final AtomicReference<Result> result = new AtomicReference<>();
        final AtomicReference<Boolean> crashed = new AtomicReference<>(false);
        final String requestId = String.valueOf(System.nanoTime());

        final Messenger replyTo = new Messenger(new Handler(handler().getLooper(), msg -> {
            Bundle data = msg.getData();
            if (!requestId.equals(data.getString(OxPluginHostService.KEY_REQUEST_ID, ""))) {
                return false;
            }
            boolean ok = data.getBoolean(OxPluginHostService.KEY_OK, false);
            result.set(new Result(ok,
                    sanitize(data.getString(OxPluginHostService.KEY_TEXT, "")),
                    data.getString(OxPluginHostService.KEY_ERROR, ""),
                    false, false));
            done.countDown();
            return true;
        }));

        final ServiceConnection connection = new ServiceConnection() {
            @Override public void onServiceConnected(ComponentName name, IBinder binder) {
                try {
                    Message msg = Message.obtain();
                    msg.what = kind;
                    msg.replyTo = replyTo;
                    Bundle args = new Bundle();
                    args.putString(OxPluginHostService.KEY_REQUEST_ID, requestId);
                    args.putString(OxPluginHostService.KEY_AGENT_ID, agentId);
                    args.putString(OxPluginHostService.KEY_PLUGINS, pluginsJson);
                    msg.setData(args);
                    new Messenger(binder).send(msg);
                } catch (RemoteException | RuntimeException failure) {
                    crashed.set(true);
                    result.set(new Result(false, "", String.valueOf(failure.getMessage()),
                            true, false));
                    done.countDown();
                }
            }

            @Override public void onServiceDisconnected(ComponentName name) {
                crashed.set(true);
                result.compareAndSet(null, new Result(false, "", "插件宿主已断开", true, false));
                done.countDown();
            }

            @Override public void onBindingDied(ComponentName name) {
                crashed.set(true);
                result.compareAndSet(null, new Result(false, "", "插件宿主进程已死亡", true, false));
                done.countDown();
            }
        };

        Intent intent = new Intent(context, OxPluginHostService.class);
        boolean bound;
        try {
            bound = context.bindService(intent, connection, Context.BIND_AUTO_CREATE);
        } catch (Throwable failure) {
            return new Result(false, "", "无法绑定插件宿主：" + failure.getMessage(), false, true);
        }
        if (!bound) {
            return new Result(false, "", "插件宿主不可用", false, true);
        }
        try {
            long waitMs = Math.max(100L, timeoutMs);
            if (!done.await(waitMs, TimeUnit.MILLISECONDS)) {
                boolean hostCrashed = Boolean.TRUE.equals(crashed.get());
                return new Result(false, "", "插件宿主响应超时",
                        hostCrashed, !hostCrashed);
            }
            Result r = result.get();
            if (r != null) return r;
            return new Result(false, "", "插件宿主未返回结果",
                    Boolean.TRUE.equals(crashed.get()), false);
        } catch (InterruptedException interrupted) {
            Thread.currentThread().interrupt();
            return new Result(false, "", "插件调用被中断", false, true);
        } finally {
            try {
                context.unbindService(connection);
            } catch (Throwable ignored) {
                // 已经断开
            }
        }
    }
}
