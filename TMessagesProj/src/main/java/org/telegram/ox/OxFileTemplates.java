package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * M4.18：默认设定文件的中性模板。
 *
 * <p>职责（以实际消费方为准）：
 * <ul>
 *   <li>{@code AGENTS.md}：Agent 的系统提示词与规则，运行时从 {@link OxAgent#agentsMd} 注入；
 *       文件只是同一内容的人类可读镜像，应用内编辑走设定文件页。</li>
 *   <li>{@code memory.md}：记忆事实源，由 {@link OxMemoryOntology} 以 ⟦oxmem⟧ 块追加写入，
 *       **不预置模板**——正文块由程序维护，塞模板会在下次重写时被丢弃并误导用户。</li>
 *   <li>{@code core.md}：由 memory.md 的 L3 条目派生写回，程序维护，不预置。</li>
 *   <li>{@code waifu.md}：回复与切句风格配置，用户可编辑。</li>
 * </ul>
 *
 * <p>模板只在文件**不存在**时生成一次；已存在的文件（哪怕被用户清空）一律不动，
 * 避免覆盖用户手写内容。模板只写中性占位说明，不含任何人设细节、私人设定或示例数据。
 */
public final class OxFileTemplates {

    private OxFileTemplates() { }

    /** 新 Agent 的中性 AGENTS.md 模板。 */
    @NonNull
    public static String agentsMd(@Nullable String agentName) {
        String name = agentName == null || agentName.trim().isEmpty()
                ? "这个 Agent" : agentName.trim();
        return "# " + name + "\n"
                + "\n"
                + "## 身份\n"
                + "（在这里写它是谁、负责什么。留空也可以正常使用。）\n"
                + "\n"
                + "## 语气与表达\n"
                + "（例：简洁直接；中文作答；不确定就说不确定。）\n"
                + "\n"
                + "## 边界\n"
                + "（例：不编造未验证的信息；涉及删除/发送等动作前先确认。）\n"
                + "\n"
                + "## 禁止\n"
                + "（例：不执行未授权的跨应用操作。）\n";
    }

    /** 中性 waifu.md 模板：回复与切句风格的空骨架。 */
    @NonNull
    public static String waifuMd() {
        return "# waifu\n"
                + "\n"
                + "# 这个文件控制回复语气与切句风格；字段留空即使用默认行为。\n"
                + "\n"
                + "称呼：\n"
                + "语气：\n"
                + "切句：\n";
    }

    /** 是否需要为新文件铺模板：只认「文件不存在」，存在即视为用户领地。 */
    public static boolean shouldSeed(@Nullable java.io.File file) {
        return file != null && !file.exists();
    }
}
