package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;
import java.util.Random;
import java.util.regex.Pattern;

/**
 * 切句引擎。纯函数，无副作用。
 *
 * <p>来源：{@code ai-lover/waifu-p0/splitter.mjs}（424 行），
 * 校准数据 29,124 条微信聊天实测 + 208 行长文实测。
 *
 * <p>两种模式：
 * <ul>
 *   <li>{@code short} 极短、不怎么打标点、念头式连发（日常聊天）</li>
 *   <li>{@code longform} 完整句子、必打句号、一行一句（认真说话）</li>
 * </ul>
 *
 * <p>设计纪律：
 * <ol>
 *   <li>纯函数 —— 不读文件、不写状态、不发网络。可单测。</li>
 *   <li>随机源可注入 —— 测试时传固定 seed，保证可复现。</li>
 *   <li>校准值从 {@link Calibration} 传入，不硬编码在逻辑里。</li>
 * </ol>
 *
 * <p><b>脱敏说明</b>：原版的 {@code HIGH_EMOTION_SOFT} / {@code HIGH_EMOTION_AFFECTION}
 * 是 waifu 场景的情绪词表。这里换成中性的「需要斟酌措辞」词表，
 * 保留「这类话真人会犹豫一下再发」的机制，去掉角色扮演色彩。
 */
public final class OxSplitter {

    // ══════════════════════════════════════════════════════
    // 词表（脱敏版）
    // ══════════════════════════════════════════════════════

    /** 情绪标点：这些组合本身就表示情绪，不删。 */
    private static final String[] EMOTION_PUNCT = {
            "！！", "？？", "！？", "？！", "……", "~", "～", "——", "..."
    };

    /** 情绪词：出现这些词，句末标点保留。 */
    private static final String[] EMOTION_WORDS = {
            "谢谢", "抱歉", "对不起", "麻烦", "辛苦", "感谢",
            "担心", "着急", "难受", "不舒服", "累", "烦",
            "太好了", "终于", "竟然", "居然", "没想到",
            "等我", "稍等", "马上", "尽快"
    };

    /**
     * 需要斟酌措辞的词（示弱类）。
     *
     * <p>原版是 waifu 场景的「舍不得 / 委屈 / 怕」。
     * 这里换成中性的：说出这些话需要组织语言，真人会停顿。
     */
    private static final String[] HESITATE_SOFT = {
            "抱歉", "对不起", "不好意思", "打扰", "麻烦你",
            "可能不太", "也许不", "恐怕", "担心", "不确定",
            "需要确认", "再想想", "考虑一下", "不太确定"
    };

    /**
     * 需要斟酌措辞的词（郑重类）。
     *
     * <p>原版是 waifu 场景的「想你 / 喜欢你 / 爱你」。
     * 这里换成：郑重表态、承诺、道歉这类需要认真说的话。
     */
    private static final String[] HESITATE_SERIOUS = {
            "保证", "承诺", "一定会", "绝不会", "郑重",
            "正式", "明确", "确定", "重要", "关键",
            "必须", "务必", "请务必", "强烈建议"
    };

    /**
     * 强标记：出现任意一个，无论句子多短都判 high。
     *
     * <p>理由：「我保证」只有 3 字，但分量明显重于「今天下雨了」。
     */
    private static final String[] STRONG_HESITATE = {
            "抱歉", "对不起", "保证", "承诺", "郑重", "务必", "强烈建议"
    };

    /** 系统错误消息特征 —— 这些不是要说的话，绝不能发出去。 */
    private static final String[] SYSTEM_ERROR_MARKERS = {
            "InvalidToolInputError",
            "CONTEXT_WINDOW_EXCEEDED",
            "tool call failed",
            "Model call failed",
            "quota exceeded",
            "rate limit",
            "API key",
            "401 Unauthorized",
            "403 Forbidden",
            "500 Internal"
    };

    private OxSplitter() {
    }

    // ══════════════════════════════════════════════════════
    // 数据结构
    // ══════════════════════════════════════════════════════

    /** 一条待发送的消息。 */
    public static final class Segment {
        /** 文本。 */
        @NonNull public final String text;
        /** 距上一条的延迟，毫秒。第一条为 0。 */
        public final int delayMs;
        /** 是否需要斟酌（影响延迟倍率）。 */
        public final boolean hesitate;

        Segment(@NonNull String text, int delayMs, boolean hesitate) {
            this.text = text;
            this.delayMs = delayMs;
            this.hesitate = hesitate;
        }

        @NonNull
        @Override
        public String toString() {
            return "Segment{" + text + ", " + delayMs + "ms}";
        }
    }

    /**
     * 校准参数。
     *
     * <p>从 {@code calibration.json} 读，或直接构造。
     * 默认值来自 29,124 条实测。
     */
    public static final class Calibration {
        /** 短消息长度中位数。 */
        public int shortMedianLen = 5;
        /** 发几条的分布。索引 1-6 对应条数。 */
        public float[] runLenDist = {0f, 0.544f, 0.223f, 0.096f, 0.041f, 0.018f, 0.01f};
        /** 按前一条长度的间隔分布（秒）。 */
        public int[] gapLe4 = {3, 6, 21};
        public int[] gap5to10 = {3, 7, 24};
        public int[] gap11to20 = {4, 8, 24};
        public int[] gap21to40 = {4, 8, 23};
        public int[] gapGt40 = {4, 10, 40};

        /** 从 JSON 构造。读不到就用默认值。 */
        @NonNull
        public static Calibration fromJson(@Nullable JSONObject root) {
            Calibration c = new Calibration();
            if (root == null) return c;
            try {
                JSONObject sh = root.optJSONObject("short");
                if (sh != null) {
                    JSONObject ml = sh.optJSONObject("msg_len");
                    if (ml != null) c.shortMedianLen = ml.optInt("median", 5);
                    JSONObject rl = sh.optJSONObject("run_len_dist");
                    if (rl != null) {
                        for (int i = 1; i <= 6; i++) {
                            c.runLenDist[i] = (float) rl.optDouble(String.valueOf(i),
                                    c.runLenDist[i]);
                        }
                    }
                }
                JSONObject g = root.optJSONObject("gap_by_len");
                if (g != null) {
                    c.gapLe4 = readGap(g, "le4", c.gapLe4);
                    c.gap5to10 = readGap(g, "5_10", c.gap5to10);
                    c.gap11to20 = readGap(g, "11_20", c.gap11to20);
                    c.gap21to40 = readGap(g, "21_40", c.gap21to40);
                    c.gapGt40 = readGap(g, "gt40", c.gapGt40);
                }
            } catch (Throwable t) {
                OxLog.w("OxSplitter", "读校准参数失败，用默认值", t);
            }
            return c;
        }

        @NonNull
        private static int[] readGap(@NonNull JSONObject g, @NonNull String key,
                                     @NonNull int[] fallback) {
            JSONObject o = g.optJSONObject(key);
            if (o == null) return fallback;
            return new int[]{
                    o.optInt("p20", fallback[0]),
                    o.optInt("p50", fallback[1]),
                    o.optInt("p80", fallback[2])
            };
        }
    }

    // ══════════════════════════════════════════════════════
    // 主入口
    // ══════════════════════════════════════════════════════

    /**
     * 把一段完整回复切成「要发送的消息序列」。
     *
     * @param text 完整回复
     * @param mode {@code "short"} / {@code "longform"} / {@code "auto"}
     * @param cal  校准参数，null 用默认值
     * @param rng  随机源，null 用 {@link Random}
     * @return 消息序列。系统错误消息返回空列表。
     */
    @NonNull
    public static List<Segment> splitForSending(@NonNull String text,
                                                @NonNull String mode,
                                                @Nullable Calibration cal,
                                                @Nullable Random rng) {
        return splitForSending(text,mode,cal,rng,false);
    }

    /** Optional per-Agent punctuation policy; the legacy overload preserves old settings. */
    @NonNull
    public static List<Segment> splitForSending(@NonNull String text,@NonNull String mode,
                                                @Nullable Calibration cal,@Nullable Random rng,
                                                boolean preservePunctuation) {
        List<Segment> out = new ArrayList<>();
        String input = text == null ? "" : text;
        if (input.trim().isEmpty()) {
            if(preservePunctuation&&!input.isEmpty())out.add(new Segment(input,0,false));
            return out;
        }
        // Existing callers retain legacy error-label filtering; preserved model prose
        // can legitimately discuss these labels and must not be silently removed.
        if (!preservePunctuation && isSystemMessage(input)) return out;
        Calibration c = cal == null ? new Calibration() : cal;
        Random r = rng == null ? new Random() : rng;
        String effMode = mode;
        if ("auto".equals(effMode) || effMode.isEmpty()) {
            int nl = countChar(input, '\n');
            int len = input.length();
            int periods = countPeriods(input);
            effMode = nl >= 2 || len > 120 || (len > 60 && periods >= 3) ? "longform" : "short";
        }
        List<String> segments = OxProtectedText.split(input, "short".equals(effMode),
                Math.max(8, c.shortMedianLen * 3), preservePunctuation);

        // Keep the calibrated short-run grouping for legacy prose. Structured blocks
        // keep their own boundaries; preserved text never receives inserted spaces.
        boolean longContent=input.length()>25&&Pattern.compile("[\\s，,]").matcher(input).find();
        if (!preservePunctuation&&"short".equals(effMode)&&!longContent&&!OxProtectedText.hasBlocks(input)) {
            int want=sampleRunLength(c.runLenDist,r);
            if(want>0&&segments.size()>want){
                int per=(int)Math.ceil((double)segments.size()/want);List<String> grouped=new ArrayList<>();
                for(int i=0;i<segments.size();i+=per){StringBuilder group=new StringBuilder();
                    for(int j=i;j<Math.min(i+per,segments.size());j++){if(group.length()>0)group.append(' ');group.append(segments.get(j));}
                    grouped.add(group.toString());
                }
                segments=grouped;
            }
        }

        // 算延迟：第一条 0，其余按「前一条长度」查分布
        for (int i = 0; i < segments.size(); i++) {
            String seg = segments.get(i);
            int delayMs = 0;
            boolean hesitate = false;
            if (i > 0) {
                int prevLen = segments.get(i - 1).length();
                int[] dist = bucketOf(prevLen, c);
                double multiplier = hesitateMultiplier(seg);
                hesitate = multiplier > 1.0;
                delayMs = (int) Math.round(sampleGap(dist, r) * 1000 * multiplier);
            }
            out.add(new Segment(seg, delayMs, hesitate));
        }
        return out;
    }

    // ══════════════════════════════════════════════════════
    // 内部
    // ══════════════════════════════════════════════════════

    /** 判断是不是系统错误/提示文本。 */
    static boolean isSystemMessage(@Nullable String raw) {
        if (raw == null) return true;
        String t = raw.trim();
        if (t.isEmpty()) return true;
        // 以警告/叉号开头
        if (t.matches("^[\\u26A0\\u274C\\u2757].*")) return true;
        for (String m : SYSTEM_ERROR_MARKERS) {
            if (t.contains(m)) return true;
        }
        return false;
    }

    /** 判断是不是结构性内容（不该切）。 */
    @Nullable
    static String isStructural(@NonNull String text) {
        if (text.contains("```")) return "code";
        if (Pattern.compile("^\\s*[-*+]\\s", Pattern.MULTILINE).matcher(text).find()
                || Pattern.compile("^\\s*\\d+[.)]\\s", Pattern.MULTILINE).matcher(text).find()) {
            return "list";
        }
        if (Pattern.compile("^\\s*\\|.*\\|\\s*$", Pattern.MULTILINE).matcher(text).find()) {
            return "table";
        }
        if (Pattern.compile("^#{1,6}\\s", Pattern.MULTILINE).matcher(text).find()) {
            return "heading";
        }
        return null;
    }

    /** 是否含情绪标记。 */
    static boolean hasEmotion(@NonNull String text) {
        for (String p : EMOTION_PUNCT) {
            if (text.contains(p)) return true;
        }
        for (String w : EMOTION_WORDS) {
            if (text.contains(w)) return true;
        }
        return false;
    }

    /** 从分布中抽样（秒）。三段线性插值。 */
    static int sampleGap(@NonNull int[] dist, @NonNull Random rng) {
        double r = rng.nextDouble();
        int p20 = dist[0], p50 = dist[1], p80 = dist[2];
        if (r < 0.2) return (int) Math.round(p20 * (r / 0.2));
        if (r < 0.8) {
            double t = (r - 0.2) / 0.6;
            return (int) Math.round(p20 + (p50 - p20) * t * 2);
        }
        double t = (r - 0.8) / 0.2;
        return (int) Math.round(p50 + (p80 - p50) * t);
    }

    /** 按分布抽「这次发几条」。 */
    static int sampleRunLength(@NonNull float[] dist, @NonNull Random rng) {
        double r = rng.nextDouble();
        double acc = 0;
        for (int k = 1; k < dist.length; k++) {
            acc += dist[k];
            if (r <= acc) return k;
        }
        return 1;
    }

    /**
     * 判断这句话是否需要斟酌，返回延迟倍率。
     *
     * <p>原版是 waifu 场景的情绪浓度（1.85 倍）。
     * 这里换成「措辞郑重程度」：道歉、承诺、郑重表态需要组织语言。
     */
    static double hesitateMultiplier(@NonNull String text) {
        boolean strong = false;
        for (String w : STRONG_HESITATE) {
            if (text.contains(w)) { strong = true; break; }
        }
        if (strong) return 1.85;

        boolean soft = false, serious = false;
        for (String w : HESITATE_SOFT) {
            if (text.contains(w)) { soft = true; break; }
        }
        for (String w : HESITATE_SERIOUS) {
            if (text.contains(w)) { serious = true; break; }
        }
        if ((soft || serious) && text.length() >= 8) return 1.85;
        if (soft || serious) return 1.3;
        return 1.0;
    }

    @NonNull
    private static int[] bucketOf(int n, @NonNull Calibration c) {
        if (n <= 4) return c.gapLe4;
        if (n <= 10) return c.gap5to10;
        if (n <= 20) return c.gap11to20;
        if (n <= 40) return c.gap21to40;
        return c.gapGt40;
    }

    private static int countChar(@NonNull String s, char ch) {
        int n = 0;
        for (int i = 0; i < s.length(); i++) if (s.charAt(i) == ch) n++;
        return n;
    }

    private static int countPeriods(@NonNull String s) {
        int n = 0;
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c == '。' || c == '！' || c == '？') n++;
        }
        return n;
    }
}
