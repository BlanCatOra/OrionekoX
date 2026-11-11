package org.telegram.ox.prompt;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * P3-3：提示词组装器——纯函数。
 *
 * <p>{@code (Profile, 历史, 记忆, 模型信息) -> 消息数组}
 *
 * <p><b>纯函数</b>：相同输入必须相同输出。不读时间、不读随机数、不碰 IO。
 * 时间通过参数传入（{@code nowMs}），这样可测。
 *
 * <p><b>11 个块按固定顺序</b>（{@link OxPromptProfile#BLOCK_ORDER}）。
 *
 * <p><b>模板变量</b>：{@code {{user}}} / {@code {{char}}} / {@code {{date}}} /
 * {@code {{memory_top}}}。缺值时<b>不留变量名</b>——替换成空串或默认值。
 *
 * <p><b>token 预算与截断优先级</b>（P3-3 明确）：
 * <ol>
 *   <li>先截 {@code examples}</li>
 *   <li>再截 {@code post_world}</li>
 *   <li><b>永不截</b> {@code system} / {@code memory_core} / {@code user}</li>
 * </ol>
 */
public final class OxPromptAssembler {

    private OxPromptAssembler() {}

    /** 一条消息。 */
    public static final class Message {
        /** role：system / user / assistant。 */
        @NonNull public final String role;
        @NonNull public final String content;
        /** 来自哪个块（诊断用）。 */
        @NonNull public final String block;
        /** 估算 token 数。 */
        public final int tokens;
        /** 被截断了吗。 */
        public final boolean truncated;

        public Message(@NonNull String role, @NonNull String content,
                       @NonNull String block, int tokens, boolean truncated) {
            this.role = role;
            this.content = content;
            this.block = block;
            this.tokens = tokens;
            this.truncated = truncated;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("role", role);
                o.put("content", content);
                o.put("block", block);
                o.put("tokens", tokens);
                o.put("truncated", truncated);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @NonNull
        @Override
        public String toString() {
            return role + "[" + block + "](" + tokens + "t)";
        }
    }

    /** 组装输入。 */
    public static final class Input {
        @NonNull public final OxPromptProfile profile;
        /** 历史消息（已按时间升序）。 */
        @NonNull public final List<Message> history;
        /** 记忆核心（永不截）。 */
        @NonNull public final String memoryCore;
        /** 记忆摘要（可截）。 */
        @NonNull public final String memoryTop;
        /** 用户输入（永不截）。 */
        @NonNull public final String userInput;
        /** 用户名（{{user}}）。 */
        @NonNull public final String userName;
        /** 角色名（{{char}}）。 */
        @NonNull public final String charName;
        /** 当前时间（毫秒）。 */
        public final long nowMs;
        /** 模型上下文上限（token）。 */
        public final int contextLimit;
        /** 端点能力。 */
        @NonNull public final OxEndpointCapability.Capability capability;

        public Input(@NonNull OxPromptProfile profile,
                     @NonNull List<Message> history,
                     @NonNull String memoryCore,
                     @NonNull String memoryTop,
                     @NonNull String userInput,
                     @NonNull String userName,
                     @NonNull String charName,
                     long nowMs,
                     int contextLimit,
                     @NonNull OxEndpointCapability.Capability capability) {
            this.profile = profile;
            this.history = history;
            this.memoryCore = memoryCore;
            this.memoryTop = memoryTop;
            this.userInput = userInput;
            this.userName = userName;
            this.charName = charName;
            this.nowMs = nowMs;
            this.contextLimit = contextLimit;
            this.capability = capability;
        }
    }

    /** 组装结果。 */
    public static final class Result {
        @NonNull public final List<Message> messages;
        /** 总 token 数。 */
        public final int totalTokens;
        /** 每个块的 token 数（按块 key）。 */
        @NonNull public final Map<String, Integer> blockTokens;
        /** 被截断的块。 */
        @NonNull public final List<String> truncatedBlocks;
        /** 超限了吗。 */
        public final boolean overLimit;
        /** 超限时指出是哪一块（第一个超的）。 */
        @NonNull public final String overLimitBlock;

        Result(@NonNull List<Message> messages, int totalTokens,
               @NonNull Map<String, Integer> blockTokens,
               @NonNull List<String> truncatedBlocks,
               boolean overLimit, @NonNull String overLimitBlock) {
            this.messages = messages;
            this.totalTokens = totalTokens;
            this.blockTokens = blockTokens;
            this.truncatedBlocks = truncatedBlocks;
            this.overLimit = overLimit;
            this.overLimitBlock = overLimitBlock;
        }

        /** 转成 OpenAI 格式的消息数组。 */
        @NonNull
        public JSONArray toOpenAiMessages() {
            JSONArray arr = new JSONArray();
            for (Message m : messages) {
                JSONObject o = new JSONObject();
                try {
                    o.put("role", m.role);
                    o.put("content", m.content);
                } catch (Exception ignored) {
                    // key 都是常量
                }
                arr.put(o);
            }
            return arr;
        }

        /** 完整文本（预览用）。 */
        @NonNull
        public String toPreviewText() {
            StringBuilder sb = new StringBuilder();
            for (Message m : messages) {
                sb.append("=== ").append(m.role).append(" [").append(m.block)
                        .append("] ").append(m.tokens).append(" token");
                if (m.truncated) sb.append("（已截断）");
                sb.append(" ===\n").append(m.content).append("\n\n");
            }
            sb.append("---\n总 token：").append(totalTokens);
            if (overLimit) {
                sb.append("\n超限：").append(overLimitBlock);
            }
            return sb.toString();
        }
    }

    // ---------- token 估算 ----------

    /**
     * 粗估 token 数。
     *
     * <p>中文按 1 字 ≈ 1 token，英文按 4 字符 ≈ 1 token。
     * 与 {@code OxPromotedStore.estimateTokens} 一致。
     */
    public static int estimateTokens(@Nullable String text) {
        if (text == null || text.isEmpty()) return 0;
        int cjk = 0, other = 0;
        for (int i = 0; i < text.length(); i++) {
            char ch = text.charAt(i);
            if (ch >= 0x4E00 && ch <= 0x9FFF) cjk++;
            else other++;
        }
        return cjk + (other + 3) / 4;
    }

    // ---------- 模板变量 ----------

    /**
     * 替换模板变量。
     *
     * <p>P3-3：缺值时<b>不留变量名</b>。{@code {{user}}} 缺值替换成「用户」，
     * {@code {{char}}} 缺值替换成「助手」，{@code {{date}}} 缺值替换成空串，
     * {@code {{memory_top}}} 缺值替换成空串。
     */
    @NonNull
    public static String applyVariables(@NonNull String template,
                                        @NonNull String userName,
                                        @NonNull String charName,
                                        @NonNull String memoryTop,
                                        long nowMs) {
        String out = template;
        out = out.replace("{{user}}", userName.isEmpty() ? "用户" : userName);
        out = out.replace("{{char}}", charName.isEmpty() ? "助手" : charName);
        out = out.replace("{{date}}", formatDate(nowMs));
        out = out.replace("{{memory_top}}", memoryTop);
        // 兜底：任何残留的 {{xxx}} 都清掉（P3-3：不留变量名）
        // 正则里 { } 都要转义，否则 Pattern 报 Syntax error。
        // 用宽松匹配：{{ 到 }} 之间任意非 } 字符——覆盖 {{}} / {{123}} / {{a-b}}。
        out = out.replaceAll("\\{\\{[^}]*\\}\\}", "");
        return out;
    }

    /** 格式化日期（{@code 2026-11-11}）。 */
    @NonNull
    public static String formatDate(long nowMs) {
        if (nowMs <= 0) return "";
        java.text.SimpleDateFormat fmt =
                new java.text.SimpleDateFormat("yyyy-MM-dd", Locale.US);
        fmt.setTimeZone(java.util.TimeZone.getTimeZone("UTC"));
        return fmt.format(new java.util.Date(nowMs));
    }

    // ---------- 组装 ----------

    /**
     * 组装消息数组。
     *
     * <p>纯函数：相同输入相同输出。
     */
    @NonNull
    public static Result assemble(@NonNull Input in) {
        Map<String, Integer> blockTokens = new LinkedHashMap<>();
        List<String> truncated = new ArrayList<>();

        // 1. 按固定顺序收集启用的块，替换变量
        Map<String, String> contents = new LinkedHashMap<>();
        for (String key : OxPromptProfile.BLOCK_ORDER) {
            String raw = contentOf(in, key);
            if (raw.isEmpty()) continue;
            contents.put(key, applyVariables(raw, in.userName, in.charName,
                    in.memoryTop, in.nowMs));
        }

        // 2. 算总 token
        int total = 0;
        for (Map.Entry<String, String> e : contents.entrySet()) {
            int t = estimateTokens(e.getValue());
            blockTokens.put(e.getKey(), t);
            total += t;
        }
        // 历史也占 token
        for (Message m : in.history) total += m.tokens;

        // 3. 超限就按优先级截断
        int limit = in.contextLimit > 0
                ? in.contextLimit
                : in.capability.maxContext;
        boolean overLimit = false;
        String overLimitBlock = "";

        if (limit > 0 && total > limit) {
            // 3a. 先截 examples
            for (String key : OxPromptProfile.TRUNCATE_FIRST) {
                if (total <= limit) break;
                if (!contents.containsKey(key)) continue;
                int before = estimateTokens(contents.get(key));
                String cut = truncateTo(contents.get(key), Math.max(0, before / 2));
                contents.put(key, cut);
                int after = estimateTokens(cut);
                blockTokens.put(key, after);
                total -= (before - after);
                truncated.add(key);
            }
            // 3b. 再截 post_world
            for (String key : OxPromptProfile.TRUNCATE_SECOND) {
                if (total <= limit) break;
                if (!contents.containsKey(key)) continue;
                int before = estimateTokens(contents.get(key));
                String cut = truncateTo(contents.get(key), Math.max(0, before / 2));
                contents.put(key, cut);
                int after = estimateTokens(cut);
                blockTokens.put(key, after);
                total -= (before - after);
                truncated.add(key);
            }
            // 3c. 还超 → 标记超限，指出哪一块
            if (total > limit) {
                overLimit = true;
                // 找最大的块（排除永不截的）
                int max = -1;
                for (Map.Entry<String, Integer> e : blockTokens.entrySet()) {
                    if (OxPromptProfile.NEVER_TRUNCATE.contains(e.getKey())) continue;
                    if (e.getValue() > max) {
                        max = e.getValue();
                        overLimitBlock = e.getKey();
                    }
                }
                if (overLimitBlock.isEmpty()) {
                    overLimitBlock = "system（永不截断，但已超限）";
                }
            }
        }

        // 4. 转成消息数组
        List<Message> messages = new ArrayList<>();
        for (Map.Entry<String, String> e : contents.entrySet()) {
            String key = e.getKey();
            String content = e.getValue();
            if (content.isEmpty()) continue;
            String role = roleFor(key, in.capability);
            messages.add(new Message(role, content, key,
                    blockTokens.getOrDefault(key, 0), truncated.contains(key)));
        }

        // 5. 插历史（在 user 之前）
        List<Message> withHistory = new ArrayList<>();
        for (Message m : messages) {
            if ("user".equals(m.block)) {
                withHistory.addAll(in.history);
            }
            withHistory.add(m);
        }

        return new Result(withHistory, total, blockTokens, truncated,
                overLimit, overLimitBlock);
    }

    /** 取某个块的内容（含特殊来源）。 */
    @NonNull
    private static String contentOf(@NonNull Input in, @NonNull String key) {
        switch (key) {
            case "memory_core":
                return in.memoryCore;
            case "memory_top":
                return in.memoryTop;
            case "user":
                return in.userInput;
            default:
                return in.profile.blockContent(key);
        }
    }

    /**
     * 某个块用什么 role。
     *
     * <p>端点不支持 system 时降级成 user（P3-4 的能力表决定）。
     */
    @NonNull
    private static String roleFor(@NonNull String block,
                                  @NonNull OxEndpointCapability.Capability cap) {
        boolean isSystemish = !"user".equals(block);
        if (isSystemish) {
            if (cap.supportsSystem) return "system";
            if (cap.supportsDeveloper) return "developer";
            return "user";  // 降级
        }
        return "user";
    }

    /**
     * 把文本截到目标 token 数。
     *
     * <p>按字符比例截，不切半个代理对。
     */
    @NonNull
    public static String truncateTo(@NonNull String text, int targetTokens) {
        if (targetTokens <= 0) return "";
        int current = estimateTokens(text);
        if (current <= targetTokens) return text;
        // 按比例估字符数
        double ratio = (double) targetTokens / current;
        int targetChars = (int) (text.length() * ratio);
        targetChars = Math.max(0, Math.min(text.length(), targetChars));
        // 不切代理对
        if (targetChars > 0 && targetChars < text.length()
                && Character.isHighSurrogate(text.charAt(targetChars - 1))) {
            targetChars--;
        }
        return text.substring(0, targetChars);
    }

    /** 语义顺序（P3-3 验收：三种端点能力组合下语义顺序一致）。 */
    @NonNull
    public static List<String> semanticOrder(@NonNull Result r) {
        List<String> out = new ArrayList<>();
        for (Message m : r.messages) {
            if (OxPromptProfile.BLOCK_ORDER.contains(m.block)) out.add(m.block);
        }
        return out;
    }
}
