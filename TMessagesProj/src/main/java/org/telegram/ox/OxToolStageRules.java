package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;


/**
 * X-05：工具阶段映射——纯函数，无 Android 依赖。
 *
 * <p>原来这段逻辑内联在 {@code OxChatSession.saveWire} 里，测试只能复制
 * 一份自己测（注释写着「跟 OxChatSession.saveWire 同逻辑（测试内联）」），
 * 重构出问题测不出来。
 *
 * <p>抽到这个类之后：
 * <ul>
 *   <li>{@code OxChatSession.saveWire} 调它</li>
 *   <li>测试也调它——测的是同一份代码</li>
 *   <li>这个类不碰 Android，纯 JVM 单测能跑</li>
 * </ul>
 *
 * <p><b>规则</b>（LB34：只按实际发生的事件推进，不自己编阶段）：
 * <ol>
 *   <li>有 {@code tool_calls} 或 role 是 {@code harness_event} → CALLING</li>
 *   <li>有 outcome 且失败 → FAILED</li>
 *   <li>有 outcome 且成功 → SUCCEEDED</li>
 *   <li>role 是 {@code assistant}（普通回复，无工具）→ IDLE</li>
 *   <li>其余（user / system / null / 空）→ null，调用方不动</li>
 * </ol>
 */
public final class OxToolStageRules {

    private OxToolStageRules() {}

    /**
     * 算出 wire 对应的工具阶段。
     *
     * @param hasToolCalls  wire 里有 {@code tool_calls}
     * @param role          wire 的 role，可为 null
     * @param hasOutcome    有没有工具结果
     * @param outcomeFailed 有结果时是否失败（{@code hasOutcome=false} 时忽略）
     * @return 目标阶段；{@code null} 表示不该改
     */
    @Nullable
    public static OxToolStage stageForWire(
            boolean hasToolCalls, @Nullable String role,
            boolean hasOutcome, boolean outcomeFailed) {
        // 1. 工具调用 / harness 事件：最高优先级
        if (hasToolCalls || "harness_event".equals(role)) {
            return OxToolStage.CALLING;
        }
        // 2. 有工具结果：判成功/失败
        if (hasOutcome) {
            return outcomeFailed
                    ? OxToolStage.FAILED
                    : OxToolStage.SUCCEEDED;
        }
        // 3. 普通 assistant 回复：回到 IDLE
        if ("assistant".equals(role)) {
            return OxToolStage.IDLE;
        }
        // 4. 其余不动
        return null;
    }

    /** 阶段的中文名（给 UI / 日志用）。 */
    @NonNull
    public static String label(@Nullable OxToolStage stage) {
        if (stage == null) return "不变";
        switch (stage) {
            case CALLING: return "调用中";
            case SUCCEEDED: return "成功";
            case FAILED: return "失败";
            case IDLE:
            default: return "空闲";
        }
    }

    /**
     * L-04：把根包的 {@link OxToolStage} 映射到 UI 层的
     * {@code OxToolStageView.Stage}。
     *
     * <p>UI 层调这个做转换，根包不依赖 UI。
     */
    @Nullable
    public static org.telegram.ox.ui.shell.OxToolStageView.Stage toViewStage(
            @Nullable OxToolStage stage) {
        if (stage == null) return null;
        switch (stage) {
            case CALLING: return org.telegram.ox.ui.shell.OxToolStageView.Stage.CALLING;
            case SUCCEEDED: return org.telegram.ox.ui.shell.OxToolStageView.Stage.SUCCEEDED;
            case FAILED: return org.telegram.ox.ui.shell.OxToolStageView.Stage.FAILED;
            case CANCELLED: return org.telegram.ox.ui.shell.OxToolStageView.Stage.CANCELLED;
            case IDLE:
            default: return org.telegram.ox.ui.shell.OxToolStageView.Stage.IDLE;
        }
    }
}