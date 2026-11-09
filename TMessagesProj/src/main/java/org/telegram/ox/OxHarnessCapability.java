package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

/**
 * Harness 连接的**实际**能力状态。
 *
 * <p>{@link OxHarnessAdapter.Capabilities} 是「这个后端理论上支持什么」，
 * 是静态声明。这里记的是「这次连接实际谈成了什么」：握手成功没有、协议
 * 版本、compact 走哪条路、能不能续轮、能不能收非文本事件。
 *
 * <p>两者不能混为一谈：枚举里有 resume 不等于这个后端真的能续轮，必须
 * 由 {@link #probe} 的真实结果决定。
 */
public final class OxHarnessCapability {

    /** 连接状态。 */
    public enum State {
        /** 没配置。 */
        UNCONFIGURED,
        /** 配置了但还没探测。 */
        UNPROBED,
        /** 探测成功。 */
        READY,
        /** 探测失败。 */
        FAILED
    }

    @NonNull public final String harness;
    @NonNull public final State state;
    /** 探测到的协议版本；未知为空串。 */
    @NonNull public final String protocolVersion;
    /** 实际可用的 compact 通道：local / harness / none。 */
    @NonNull public final String compact;
    /** 实际能续轮。 */
    public final boolean resume;
    /** 实际能收非文本事件。 */
    public final boolean nonTextEvents;
    /** 失败原因；成功为空串。 */
    @NonNull public final String error;

    private OxHarnessCapability(@NonNull String harness, @NonNull State state,
                                @NonNull String protocolVersion, @NonNull String compact,
                                boolean resume, boolean nonTextEvents, @NonNull String error) {
        this.harness = harness;
        this.state = state;
        this.protocolVersion = protocolVersion;
        this.compact = compact;
        this.resume = resume;
        this.nonTextEvents = nonTextEvents;
        this.error = error;
    }

    /** 没配置。 */
    @NonNull
    public static OxHarnessCapability unconfigured(@NonNull String harness) {
        return new OxHarnessCapability(harness, State.UNCONFIGURED, "", "none", false, false, "");
    }

    /** 配置了但没探测。 */
    @NonNull
    public static OxHarnessCapability unprobed(@NonNull String harness) {
        return new OxHarnessCapability(harness, State.UNPROBED, "", "none", false, false, "");
    }

    /** 探测失败。 */
    @NonNull
    public static OxHarnessCapability failed(@NonNull String harness, @NonNull String error) {
        return new OxHarnessCapability(harness, State.FAILED, "", "none", false, false, error);
    }

    /**
     * 探测成功。
     *
     * <p>能力只从**实际握手结果**里取，不从静态枚举抄。握手没说的字段
     * 一律按不支持处理，不猜。
     */
    @NonNull
    public static OxHarnessCapability ready(@NonNull String harness, @Nullable JSONObject handshake) {
        String version = handshake == null ? "" : handshake.optString("protocolVersion", "");
        String compact = "none";
        boolean resume = false;
        boolean nonText = false;
        if (handshake != null) {
            JSONObject caps = handshake.optJSONObject("capabilities");
            if (caps != null) {
                if (caps.optBoolean("compact", false)) compact = "harness";
                resume = caps.optBoolean("resume", false);
                nonText = caps.optBoolean("nonTextEvents", false);
            }
            // 后端明确说支持 /compact 才算 harness compact。
            if (compact.equals("none") && handshake.optBoolean("supportsCompact", false)) {
                compact = "harness";
            }
        }
        // 本地 compact 不依赖后端，只要握手成功就能用。
        if (compact.equals("none")) compact = "local";
        return new OxHarnessCapability(harness, State.READY, version, compact, resume, nonText, "");
    }

    /** 给 UI 和诊断用的一行摘要。 */
    @NonNull
    public String summary() {
        switch (state) {
            case UNCONFIGURED:
                return harness + "：未配置";
            case UNPROBED:
                return harness + "：已配置，未探测";
            case FAILED:
                return harness + "：连接失败（" + error + "）";
            default:
                return harness + "：就绪 · 协议 " + (protocolVersion.isEmpty() ? "未知" : protocolVersion)
                        + " · compact " + compact
                        + " · 续轮 " + (resume ? "支持" : "不支持")
                        + " · 非文本事件 " + (nonTextEvents ? "支持" : "不支持");
        }
    }

    /** 能不能真的发一轮。 */
    public boolean usable() {
        return state == State.READY;
    }
}
