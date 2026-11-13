package org.telegram.ox;

import org.telegram.ox.memory.OxMemoryStoreImpl;
import org.telegram.ox.memory.OxMemoryStoreApi;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.List;

/**
 * 一轮对话的 system prompt 组装：人格 + 记忆注入 + 上下文压缩。
 *
 * <p><b>为什么有这个类</b>：P6 删掉 {@code org.telegram.ox.OxAgentsBridge}
 * 时，里面的 {@code appendMemoryContext}（约 80 行）跟着消失了。那段代码是
 * 「Agent 记得你之前说过什么」的唯一实现 —— 记忆库摘要、按遗忘曲线排序的
 * 召回、超阈值时的历史压缩，全在里面。删掉之后 {@link OxMemoryStore}
 * 这个几千行的记忆库变成了只写不读的死存储：聊过的内容进得去，模型永远
 * 看不到。
 *
 * <p>这里是把那段逻辑搬出来，去掉 Telegram 依赖（原来要读
 * {@code TLRPC.Chat} 拿群标题，现在群标题由调用方传）。
 *
 * <h3>三段注入</h3>
 * <ol>
 *   <li><b>上下文压缩</b> —— 历史超过 {@code agent.memoryThreshold} 条
 *       （或 token 压力超过 {@code contextLength} 的 45%）时，把较早的
 *       对话写进记忆库，只保留最近 keep 条原文。写完顺手异步触发
 *       {@link OxMemoryDistiller} 做摘要提炼。</li>
 *   <li><b>记忆库摘要</b> —— {@link OxMemoryStore#digest} 给出的
 *       「事实 + 摘要」条目，按重要性排序。</li>
 *   <li><b>按当前消息召回</b> —— {@link OxMemoryStore#recall} 走遗忘曲线
 *       排序，条数由 {@code agent.memoryRecall} 决定。</li>
 * </ol>
 *
 * <p>外部 harness（Claude Code / OpenCode 那些）走另一条路：它们的上下文
 * 由 harness 自己管，我们不能跟它抢压缩权，所以只做「桥接」——
 * 见 {@link OxMemoryBridge}。
 */
public final class OxMemoryContext {

    private static final String TAG = "OxMemoryContext";

    /** 不压缩时保留的最近原文条数。 */
    private static final int DEFAULT_KEEP_RECENT = 20;

    /** 摘要进 system 的字符上限。 */
    private static final int DIGEST_MAX_CHARS = 1600;

    private OxMemoryContext() {
    }

    /**
     * 组装结果。
     *
     * <p>{@code from} 是调用方应该从历史列表的哪一条开始原样发送 ——
     * 之前的都被压缩进记忆库了。
     */
    public static final class Built {
        /** 完整 system prompt。 */
        @NonNull public final String system;
        /** 历史列表里第一条还要原样发的下标。 */
        public final int from;

        Built(@NonNull String system, int from) {
            this.system = system;
            this.from = from;
        }
    }

    /**
     * 一个普通（非群聊、非 harness）对话轮次的 system prompt。
     *
     * @param agent        当前 Agent，读它的 memoryMode / memoryThreshold / memoryRecall / contextLength
     * @param userText     这一轮用户输入，用来做召回查询
     * @param history      完整历史（按时间正序）
     */
    @NonNull
    public static Built build(@NonNull OxAgent agent, @Nullable String userText,
                              @Nullable List<OxChatEntry> history) {
        return build(agent, userText, history, null, null);
    }

    /**
     * 同上，另加群聊与引用回复两种语境。
     *
     * @param groupTitle     群聊标题；普通对话传 null
     * @param quoted         {@code "名字\u0000原文"} 形式的引用；没有引用传 null
     */
    @NonNull
    public static Built build(@NonNull OxAgent agent, @Nullable String userText,
                              @Nullable List<OxChatEntry> history,
                              @Nullable String groupTitle,
                              @Nullable String quoted) {
        StringBuilder sb = new StringBuilder();

        // ---- 1. 人格 ----
        //
        // M-01：agentsMd + 五类人格模块。
        // 硬约束：五类全关时 OxPersonaModule.compose 原样返回 agentsMd，
        // 拼出来的提示词与没有这个功能时逐字节一致。
        String persona = org.telegram.ox.OxPersonaModule.compose(
                agent.agentsMd, agent.persona);
        if (!persona.isEmpty()) {
            sb.append(persona);
        }

        // ---- 2. 群聊语境 ----
        if (groupTitle != null && !groupTitle.isEmpty()) {
            if (sb.length() > 0) sb.append("\n\n");
            sb.append("# 群聊模式\n你正在群聊「").append(groupTitle)
                    .append("」中以普通成员身份发言。只回复与当前消息相关的内容，")
                    .append("称呼用户时保持自然。");
            if (agent.tgId != 0) {
                sb.append("你的群内用户名是 @agent_")
                        .append(Math.abs(agent.tgId) % 100000)
                        .append("，别人 @ 这个用户名就是在叫你。");
            }
            sb.append("不要提及自己是本地合成的账号。");
        }

        // ---- 3. 引用回复 ----
        if (quoted != null && !quoted.isEmpty()) {
            int sep = quoted.indexOf('\u0000');
            String who = sep < 0 ? quoted : quoted.substring(0, sep);
            String text = sep < 0 ? "" : quoted.substring(sep + 1);
            if (!text.isEmpty()) {
                if (sb.length() > 0) sb.append("\n\n");
                sb.append("# 引用\n用户这条消息是在回复「").append(who)
                        .append("」的这段话：\n> ").append(text.replace("\n", "\n> "));
            }
        }

        // ---- 4. L3 常驻核心记忆（R01 / D04：严格按 L3 -> L2 -> L1 顺序注入，淘汰孤立 memory.txt 双轨分叉） ----
        String l3Block = "";
        try {
            if (isMemoryOn() && !OxMemoryStoreApi.MODE_OFF.equals(agent.memoryMode)) {
                l3Block = org.telegram.ox.memory.OxMemoryLayers.buildL3PromptBlock(agent.id);
            }
        } catch (Throwable t) {
            OxRuntime.w(TAG + ".l3Block", t);
        }
        if (!l3Block.isEmpty()) {
            if (sb.length() > 0) sb.append("\n\n");
            sb.append("# 常驻核心记忆（L3）\n").append(l3Block);
        }

        // ---- 5. L2 结构化事实与 L1 摘要召回 ----
        int from = injectLibrary(sb, agent, userText, history);

        return new Built(sb.toString(), from);
    }

    /**
     * 记忆库注入：压缩 + 摘要 + 召回。返回历史里第一条还要原样发的下标。
     *
     * <p>P6 前这段叫 {@code appendMemoryContext}，逻辑逐条保留：
     * <ul>
     *   <li>非本地 API（走 harness）时不做压缩，只桥接记忆</li>
     *   <li>记忆关掉时直接返回默认的最近 20 条</li>
     *   <li>历史超过阈值或 token 压力 → 压缩，keep 条数按两者取严</li>
     *   <li>压缩后异步入蒸馏队列，不阻塞本轮</li>
     * </ul>
     */
    private static int injectLibrary(@NonNull StringBuilder system, @NonNull OxAgent agent,
                                     @Nullable String query, @Nullable List<OxChatEntry> history) {
        int size = history == null ? 0 : history.size();
        int defaultFrom = Math.max(0, size - DEFAULT_KEEP_RECENT);

        // 外部 harness：上下文归它管，我们只桥接，不抢压缩权。
        if (!OxHarnessAdapter.isLocalApi(agent)) {
            if (!OxHarnessTransport.supports(agent.harness)) OxHarnessAdapter.maybeCompact(agent, history,
                    agent.memoryThreshold > 0 ? agent.memoryThreshold : 45);
            String bridge = OxMemoryBridge.harnessContext(agent.id, query);
            if (system.length() > 0) system.append("\n\n");
            if (bridge.isEmpty()) {
                system.append("# 外部 Harness\n上下文与 compact 由「")
                        .append(OxHarnessAdapter.label(agent.harness))
                        .append("」管理。本地记忆桥接可用，但当前无记忆可注入。");
            } else {
                system.append(bridge);
            }
            return OxHarnessTransport.supports(agent.harness) ? 0 : defaultFrom;
        }

        String mode = agent.memoryMode == null || agent.memoryMode.isEmpty()
                ? OxMemoryStoreApi.MODE_NORMAL : agent.memoryMode;
        if (OxMemoryStoreApi.MODE_OFF.equals(mode) || !isMemoryOn()) return defaultFrom;

        int threshold = agent.memoryThreshold > 0 ? agent.memoryThreshold : 45;
        // R13：没有显式上下文设置时，用性能档位 × 设备能力的预算，而不是"不限"。
        org.telegram.ox.perf.OxPerfBudget.Values perf =
                org.telegram.ox.perf.OxPerfBudget.current();
        int window = agent.contextLength > 0 ? agent.contextLength : perf.contextTokens;
        int estimatedTokens = OxContextCompactor.estimateTokens(history);
        // 输入上限是硬约束（F02）：超了必须裁，不看记忆模式。
        //
        // contextLength 是「带几条历史」的软阈值（45% 触发压缩），
        // inputLimit 是「请求体最多多少 token」的硬上限。后者超了
        // 后端会直接报错，所以优先级更高。
        boolean overInputLimit = agent.inputLimit > 0 && estimatedTokens > agent.inputLimit;
        boolean tokenPressure = overInputLimit
                || (window > 0 && estimatedTokens > window * 45 / 100);

        int from = defaultFrom;
        String digest = OxMemoryStoreImpl.get().digest(agent.id, DIGEST_MAX_CHARS);

        // M5.17：「自动摘要」开关此前无人消费。关闭时只按窗口截断，不把旧消息写进记忆库、
        // 也不触发蒸馏——这是用户关掉它的本意（不想让 App 悄悄改写记忆）。
        boolean autoSummary = org.telegram.ox.OxMode.isAutoSummaryOn();
        if ((size > threshold || tokenPressure) && !autoSummary) {
            int keep = Math.max(8, threshold / 3);
            if (tokenPressure) {
                int budget = overInputLimit
                        ? Math.max(256, agent.inputLimit * 90 / 100)
                        : Math.max(256, window * 55 / 100);
                keep = Math.max(4, OxContextCompactor.keepByTokens(history, budget));
            }
            from = Math.max(0, size - Math.min(keep, Math.max(1, size - 1)));
        } else if (size > threshold || tokenPressure) {
            int keep = Math.max(8, threshold / 3);
            if (tokenPressure) {
                // 有硬上限就按硬上限算预算，否则用上下文窗口的 55%。
                int budget;
                if (overInputLimit) {
                    budget = Math.max(256, agent.inputLimit * 90 / 100);
                } else {
                    budget = Math.max(256, window * 55 / 100);
                }
                keep = Math.max(4, OxContextCompactor.keepByTokens(history, budget));
            }
            keep = Math.min(keep, Math.max(1, size - 1));
            OxMemoryStore.CompressResult cr =
                    (OxMemoryStore.CompressResult) OxMemoryStoreImpl.get().compressHistory(agent.id, history, keep);
            from = Math.max(0, size - keep);
            if (cr.ingested > 0) {
                if (system.length() > 0) system.append("\n\n");
                system.append("# 上下文压缩\n较早的 ").append(cr.ingested)
                        .append(" 条消息已写入本地记忆库，下面只保留最近 ").append(keep)
                        .append(" 条原文与压缩摘要。需要细节时调用 recall 或 memory_search 查证。");
                if (tokenPressure) {
                    system.append("（token 压力触发：约 ").append(estimatedTokens).append(" tokens）");
                }
                if (cr.batchTo > cr.batchFrom && cr.batchTo <= size) {
                    // 异步入队，本轮不等它。
                    OxMemoryDistiller.distill(agent,
                            history.subList(cr.batchFrom, cr.batchTo), cr.previousSummary);
                }
            }
            if (cr.digest != null && !cr.digest.isEmpty()) digest = cr.digest;
        }

        if (digest != null && !digest.isEmpty()) {
            if (system.length() > 0) system.append("\n\n");
            String modeLabel = OxMemoryStoreApi.MODE_SEMANTIC.equals(mode)
                    ? "本地语义（LSA 离线模型）"
                    : (OxMemoryStoreApi.MODE_VECTOR.equals(mode)
                            ? "词面混合（哈希投影，非语义向量）" : "普通模式");
            system.append("# 记忆库摘要（").append(modeLabel).append("）\n").append(digest);
        }

        String q = query == null ? "" : query.trim();
        // R13：Agent 显式值 > 全局显式设置 > 性能档位/设备预算。
        int recallLimit = org.telegram.ox.perf.OxPerfBudget.forAgentRecall(agent.memoryRecall);
        String recall = OxMemoryStoreImpl.get().recall(agent.id, q, recallLimit, mode);
        if (recall != null && !recall.isEmpty()) {
            if (system.length() > 0) system.append("\n\n");
            system.append("# 与当前消息相关的记忆（按遗忘曲线排序）\n").append(recall);
        }

        if (system.length() > 0) system.append("\n\n");
        system.append("# 记忆使用规则\n如果用户提到过去的事情而你不确定，先调用 recall 或 memory_search 查证；"
                + "不要把猜测说成事实。确认过的记忆可以引用日期；同一主题有冲突时，以时间最新的事实条目为准，"
                + "旧对话与摘要只作历史参考。未找到时明确说没有记录。");

        return from;
    }

    /**
     * 记忆总开关。
     *
     * <p>设置页「记忆 → 记忆总开关」写的是 {@code OxMode.setMemoryOn}，
     * 这里读同一个键。读失败当开 —— 用户装完就该有记忆，不能因为
     * prefs 读不到就静默关掉。
     */
    public static boolean isMemoryOn() {
        try {
            return OxMode.isMemoryOn();
        } catch (Throwable t) {
            return true;
        }
    }
}
