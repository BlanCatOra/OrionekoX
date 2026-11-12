package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * M5.3 / Q8=A+简版测评问卷：12 题情境双极简版测评（生成 MBTI + 大五人格初始推荐配置）。
 *
 * <p>设计边界：
 * <ul>
 *   <li>仅用于辅助用户为 Agent 快速生成可解释的性格初始槽位，不声称临床或心理学诊断结论。</li>
 *   <li>纯函数确定性计算：相同作答永远得到相同的 MBTI 四维得分与大五突出维度。</li>
 *   <li>未点击「应用」前绝不修改任何持久化配置；应用后用户仍可逐项手动修改或关闭。</li>
 * </ul>
 */
public final class OxPersonaQuiz {

    private OxPersonaQuiz() {}

    /** 单道双极情境题。score 取值 -2..+2：负值偏向 leftPole，正值偏向 rightPole。 */
    public static final class Question {
        public final int index;
        @NonNull public final String dimension;
        @NonNull public final String prompt;
        @NonNull public final String leftPole;
        @NonNull public final String rightPole;

        Question(int index, @NonNull String dimension, @NonNull String prompt,
                 @NonNull String leftPole, @NonNull String rightPole) {
            this.index = index;
            this.dimension = dimension;
            this.prompt = prompt;
            this.leftPole = leftPole;
            this.rightPole = rightPole;
        }
    }

    /** 12 道固定情境题：前 8 题覆盖 MBTI 四维（各 2 题），后 4 题覆盖大五其余四维（外向性复用 E/I）。 */
    @NonNull
    public static final List<Question> QUESTIONS = Collections.unmodifiableList(Arrays.asList(
            new Question(0, "EI", "1. 对话开场与互动节奏上，你希望 TA 更偏向：",
                    "安静内敛、留白倾听 (I)", "主动热络、积极搭话 (E)"),
            new Question(1, "EI", "2. 面对长话题讨论时，TA 的表达能量更像：",
                    "先深思熟虑再精炼回应 (I)", "边聊边碰撞想法、气氛活跃 (E)"),
            new Question(2, "SN", "3. 解释问题与观察事物时，TA 更关注：",
                    "眼前事实、具体细节与步骤 (S)", "背后规律、联想与未来可能 (N)"),
            new Question(3, "SN", "4. 给出建议的切入点，你希望 TA 优先提供：",
                    "已验证的稳妥经验与实操清单 (S)", "新颖视角、概念框架与启发 (N)"),
            new Question(4, "TF", "5. 当你遇到困扰求助时，TA 的第一反应是：",
                    "先拆解因果逻辑与利弊得失 (T)", "先共情体察情绪与个人感受 (F)"),
            new Question(5, "TF", "6. 评价一件有争议的事时，TA 更看重：",
                    "客观标准、原则与一致性 (T)", "具体处境、善意与人际温度 (F)"),
            new Question(6, "JP", "7. 处理多任务与计划安排时，TA 的习惯是：",
                    "提前排好优先级、按节点推进 (J)", "保持弹性空间、随情况灵活调整 (P)"),
            new Question(7, "JP", "8. 在日常协作收尾方式上，TA 更倾向：",
                    "明确结论、清点待办并闭环 (J)", "开放延展、保留继续探索余地 (P)"),
            new Question(8, "openness", "9. 对待陌生领域与非传统点子，TA 的态度：",
                    "审慎务实、聚焦已知范围", "高度好奇、乐于尝试新奇表达（高开放性）"),
            new Question(9, "conscientiousness", "10. 对待细节核查与承诺执行，TA 的严谨度：",
                    "松弛随性、不拘小节", "条理自律、言出必查（高尽责性）"),
            new Question(10, "agreeableness", "11. 出现意见分歧时，TA 的沟通姿态：",
                    "直率锋利、有问题当面指出", "温和包容、照顾合作感受（高宜人性）"),
            new Question(11, "neuroticism", "12. 对语气变化与情绪起伏的敏感程度：",
                    "情绪平稳冷静、不易波动", "细腻敏锐、容易共鸣起伏（高情绪敏感）")
    ));

    /** 测评推算结果。 */
    public static final class Result {
        @NonNull public final String mbtiType;
        @NonNull public final String mbtiLabel;
        @NonNull public final List<String> prominentBigFive;
        @NonNull public final Map<String, String> bigFiveLevels;
        @NonNull public final String rationale;

        Result(@NonNull String mbtiType,
               @NonNull String mbtiLabel,
               @NonNull List<String> prominentBigFive,
               @NonNull Map<String, String> bigFiveLevels,
               @NonNull String rationale) {
            this.mbtiType = mbtiType;
            this.mbtiLabel = mbtiLabel;
            this.prominentBigFive = Collections.unmodifiableList(new ArrayList<>(prominentBigFive));
            this.bigFiveLevels = Collections.unmodifiableMap(new LinkedHashMap<>(bigFiveLevels));
            this.rationale = rationale;
        }

        /**
         * 将推荐的 MBTI 与大五维度写入一份新的 persona JSON（保留用户原有的价值观/依恋/风格设置）。
         */
        @NonNull
        public JSONObject applyToPersona(@Nullable JSONObject existing) {
            JSONObject out;
            try {
                out = existing == null ? new JSONObject() : new JSONObject(existing.toString());
            } catch (Throwable t) {
                out = new JSONObject();
            }
            try {
                JSONObject slots = out.optJSONObject("slots");
                if (slots == null) {
                    slots = new JSONObject();
                    out.put("slots", slots);
                }

                JSONObject mbtiObj = new JSONObject();
                mbtiObj.put("enabled", new JSONArray().put(mbtiType));
                slots.put(OxPersonaModule.MBTI, mbtiObj);

                JSONObject big5Obj = new JSONObject();
                JSONArray b5Arr = new JSONArray();
                for (String k : prominentBigFive) b5Arr.put(k);
                big5Obj.put("enabled", b5Arr);
                JSONObject lvObj = new JSONObject();
                for (Map.Entry<String, String> e : bigFiveLevels.entrySet()) {
                    lvObj.put(e.getKey(), e.getValue());
                }
                big5Obj.put("levels", lvObj);
                slots.put(OxPersonaModule.BIGFIVE, big5Obj);
            } catch (Throwable ignored) { }
            return out;
        }
    }

    /** 把任意分值安全夹到 -2..+2。 */
    public static int clampScore(int raw) {
        return Math.max(-2, Math.min(2, raw));
    }

    /**
     * 根据 12 题作答数组（长度不足补 0，越界夹到 -2..+2）计算推荐配置与得分说明。
     */
    @NonNull
    public static Result evaluate(@Nullable int[] rawAnswers) {
        int[] a = new int[QUESTIONS.size()];
        if (rawAnswers != null) {
            for (int i = 0; i < Math.min(a.length, rawAnswers.length); i++) {
                a[i] = clampScore(rawAnswers[i]);
            }
        }

        // MBTI 四轴：左负右正（0: I/E, 1: S/N, 2: T/F, 3: J/P）
        int ei = a[0] + a[1]; // >0 => E, <=0 => I
        int sn = a[2] + a[3]; // >0 => N, <=0 => S
        int tf = a[4] + a[5]; // >0 => F, <=0 => T
        int jp = a[6] + a[7]; // >0 => P, <=0 => J

        String c1 = ei > 0 ? "E" : "I";
        String c2 = sn >= 0 ? "N" : "S";
        String c3 = tf >= 0 ? "F" : "T";
        String c4 = jp > 0 ? "P" : "J";
        String mbti = c1 + c2 + c3 + c4;

        OxPersonaModule.Module mbtiMod = OxPersonaModule.MODULES.get(OxPersonaModule.MBTI);
        String mbtiLabel = (mbtiMod != null && mbtiMod.slots.containsKey(mbti))
                ? mbtiMod.slots.get(mbti) : mbti;

        // 大五维度：openness(a[8]), conscientiousness(a[9]), extraversion(ei), agreeableness(a[10]), neuroticism(a[11])
        Map<String, String> levels = new LinkedHashMap<>();
        List<String> prominent = new ArrayList<>();

        putBig5(levels, prominent, "openness", a[8], 1, -1);
        putBig5(levels, prominent, "conscientiousness", a[9], 1, -1);
        putBig5(levels, prominent, "extraversion", ei, 2, -2);
        putBig5(levels, prominent, "agreeableness", a[10], 1, -1);
        putBig5(levels, prominent, "neuroticism", a[11], 1, -1);

        OxPersonaModule.Module b5Mod = OxPersonaModule.MODULES.get(OxPersonaModule.BIGFIVE);
        List<String> promLabels = new ArrayList<>();
        for (String k : prominent) {
            String l = b5Mod != null ? b5Mod.slots.get(k) : null;
            promLabels.add(l == null ? k : l);
        }

        StringBuilder why = new StringBuilder();
        why.append("推荐 MBTI：").append(mbtiLabel)
           .append("\n• 能量方向：").append(c1).append("（得分 ").append(signed(ei)).append("）")
           .append(" · 信息感知：").append(c2).append("（得分 ").append(signed(sn)).append("）")
           .append("\n• 判断方式：").append(c3).append("（得分 ").append(signed(tf)).append("）")
           .append(" · 行动节奏：").append(c4).append("（得分 ").append(signed(jp)).append("）")
           .append("\n大五突出维度：")
           .append(promLabels.isEmpty() ? "均衡（无单一极端突出项）" : join(promLabels));

        return new Result(mbti, mbtiLabel, prominent, levels, why.toString());
    }

    private static void putBig5(@NonNull Map<String, String> levels,
                                @NonNull List<String> prominent,
                                @NonNull String key,
                                int score,
                                int highThreshold,
                                int lowThreshold) {
        if (score >= highThreshold) {
            levels.put(key, "high");
            prominent.add(key);
        } else if (score <= lowThreshold) {
            levels.put(key, "low");
        } else {
            levels.put(key, "balanced");
        }
    }

    @NonNull
    private static String signed(int v) {
        return v > 0 ? ("+" + v) : String.valueOf(v);
    }

    @NonNull
    private static String join(@NonNull List<String> items) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < items.size(); i++) {
            if (i > 0) sb.append("、");
            sb.append(items.get(i));
        }
        return sb.toString();
    }
}
