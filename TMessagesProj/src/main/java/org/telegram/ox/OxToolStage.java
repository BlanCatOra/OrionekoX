package org.telegram.ox;

/**
 * L-04：工具阶段枚举。
 *
 * <p>原来嵌在 {@code ui.shell.OxToolStageView} 里，导致根包（{@code OxToolStageRules}）
 * 必须反向依赖 UI 层。抽到根包之后，根包不再依赖 {@code ui.shell}。
 *
 * <p>{@code OxToolStageView.Stage} 保留为别名，UI 代码不用改。
 */
public enum OxToolStage {
    IDLE,
    CALLING,
    SUCCEEDED,
    FAILED,
    CANCELLED,
}
