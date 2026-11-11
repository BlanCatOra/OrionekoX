package org.telegram.ox.voice;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * P6-4：语音消息发送。
 *
 * <p><b>三条要求</b>（P6-4 明确）：
 * <ol>
 *   <li>单条语音合成与发送</li>
 *   <li><b>文本先过 OutputGuard 再进 TTS</b>——不能绕过输出控制</li>
 *   <li>支持 <b>vocal events</b>（{@code [笑]}、{@code [叹气]}）</li>
 * </ol>
 *
 * <p><b>为什么必须先过 OutputGuard</b>：语音消息和文字消息是同一个出口。
 * 文字被拦的内容，转成语音就不拦了，等于开了个后门。
 */
public final class OxVoiceMessageSender {

    private OxVoiceMessageSender() {}

    /** vocal event 的正则：{@code [笑]} / {@code [叹气]} 这类方括号标记。 */
    private static final Pattern VOCAL_EVENT = Pattern.compile("\\[([^\\]]{1,8})]");

    /** 已知的 vocal event 及其对应的语音处理。 */
    @NonNull
    public static final List<String> KNOWN_VOCALS = Collections.unmodifiableList(
            java.util.Arrays.asList("笑", "轻笑", "大笑", "叹气", "停顿", "吸气",
                    "呼气", "咳嗽", "嗯", "啊"));

    /** 发送结果。 */
    public static final class SendResult {
        /** 成功了吗。 */
        public final boolean ok;
        /** 被 OutputGuard 拦了吗。 */
        public final boolean blocked;
        /** 拦它的规则 id。 */
        @NonNull public final String ruleId;
        /** 实际送去 TTS 的文本（vocal events 已剥离）。 */
        @NonNull public final String ttsText;
        /** 识别出的 vocal events。 */
        @NonNull public final List<String> vocals;
        /** 音频字节数。 */
        public final long audioBytes;
        /** 说明。 */
        @NonNull public final String reason;

        SendResult(boolean ok, boolean blocked, @NonNull String ruleId,
                   @NonNull String ttsText, @NonNull List<String> vocals,
                   long audioBytes, @NonNull String reason) {
            this.ok = ok;
            this.blocked = blocked;
            this.ruleId = ruleId;
            this.ttsText = ttsText;
            this.vocals = Collections.unmodifiableList(new ArrayList<>(vocals));
            this.audioBytes = audioBytes;
            this.reason = reason;
        }

        @NonNull
        public String toLogLine() {
            if (blocked) return "语音消息被拦：" + ruleId + "（" + reason + "）";
            if (!ok) return "语音消息失败：" + reason;
            return "语音消息 OK / " + audioBytes + " 字节 / " + vocals.size()
                    + " 个 vocal event";
        }
    }

    /** OutputGuard 判定接口（调用方注入）。 */
    public interface Guard {
        /**
         * 判一段文本。
         *
         * @return true = 拦，false = 放行
         */
        boolean shouldBlock(@NonNull String text);
    }

    /** TTS 合成接口。 */
    public interface Synthesizer {
        /**
         * 合成一段文本。
         *
         * @return 音频字节数；失败返回 -1
         */
        long synthesize(@NonNull String text);
    }

    /**
     * 发送一条语音消息。
     *
     * <p>P6-4：<b>文本先过 OutputGuard 再进 TTS</b>。
     *
     * @param text   原始文本（含 vocal events）
     * @param guard  OutputGuard 判定
     * @param tts    TTS 合成
     * @return 结果
     */
    @NonNull
    public static SendResult send(@Nullable String text,
                                  @Nullable Guard guard,
                                  @Nullable Synthesizer tts) {
        if (text == null || text.trim().isEmpty()) {
            return new SendResult(false, false, "", "", new ArrayList<>(), 0,
                    "文本为空");
        }

        // 1. 先过 OutputGuard——用原文判，不剥离 vocal events
        //
        // 为什么用原文：vocal events 也可能承载语义（[笑] 在某些上下文里
        // 是嘲讽）。先判原文，再剥离。
        if (guard != null && guard.shouldBlock(text)) {
            return new SendResult(false, true, "output_guard", "", new ArrayList<>(), 0,
                    "OutputGuard 拦截");
        }

        // 2. 剥离 vocal events
        List<String> vocals = new ArrayList<>();
        String ttsText = stripVocalEvents(text, vocals);

        if (ttsText.trim().isEmpty()) {
            return new SendResult(false, false, "", "", vocals, 0,
                    "剥离 vocal events 后没有可合成内容");
        }

        // 3. 合成
        if (tts == null) {
            return new SendResult(false, false, "", ttsText, vocals, 0,
                    "没有 TTS");
        }
        long bytes;
        try {
            bytes = tts.synthesize(ttsText);
        } catch (Throwable t) {
            return new SendResult(false, false, "", ttsText, vocals, 0,
                    "TTS 异常：" + t.getMessage());
        }
        if (bytes <= 0) {
            return new SendResult(false, false, "", ttsText, vocals, 0,
                    "TTS 返回 0 字节");
        }

        return new SendResult(true, false, "", ttsText, vocals, bytes, "");
    }

    /**
     * 剥离 vocal events。
     *
     * <p>{@code [笑]} 这类标记不进 TTS——它们由播放层处理（或忽略）。
     *
     * @param text   原文
     * @param out    识别出的 vocal events（输出参数）
     * @return 剥离后的文本
     */
    @NonNull
    public static String stripVocalEvents(@Nullable String text,
                                          @NonNull List<String> out) {
        if (text == null || text.isEmpty()) return "";
        Matcher m = VOCAL_EVENT.matcher(text);
        StringBuffer sb = new StringBuffer();
        while (m.find()) {
            String v = m.group(1);
            if (isKnownVocal(v)) {
                out.add(v);
                m.appendReplacement(sb, "");
            } else {
                // 不认识的方括号内容原样保留——可能是正常文本
                m.appendReplacement(sb, Matcher.quoteReplacement(m.group(0)));
            }
        }
        m.appendTail(sb);
        return sb.toString().trim();
    }

    /** 是已知的 vocal event 吗。 */
    public static boolean isKnownVocal(@Nullable String v) {
        return v != null && KNOWN_VOCALS.contains(v);
    }

    /** 提取 vocal events（不剥离）。 */
    @NonNull
    public static List<String> extractVocalEvents(@Nullable String text) {
        List<String> out = new ArrayList<>();
        if (text == null || text.isEmpty()) return out;
        Matcher m = VOCAL_EVENT.matcher(text);
        while (m.find()) {
            String v = m.group(1);
            if (isKnownVocal(v)) out.add(v);
        }
        return out;
    }

    /** 转成 {@code ox_voice_sessions} 的附加信息（诊断用）。 */
    @NonNull
    public static JSONObject toJson(@NonNull SendResult r) {
        JSONObject o = new JSONObject();
        try {
            o.put("ok", r.ok);
            o.put("blocked", r.blocked);
            o.put("rule_id", r.ruleId);
            o.put("tts_text", r.ttsText);
            o.put("audio_bytes", r.audioBytes);
            org.json.JSONArray arr = new org.json.JSONArray();
            for (String v : r.vocals) arr.put(v);
            o.put("vocals", arr);
            o.put("reason", r.reason);
        } catch (Exception ignored) {
            // key 都是常量
        }
        return o;
    }

    /** 全部已知 vocal events。 */
    @NonNull
    public static List<String> knownVocals() {
        return KNOWN_VOCALS;
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return String.format(Locale.US,
                "语音消息会先把文本交给输出控制（OutputGuard）判定，"
                        + "被拦的内容不会送去合成。"
                        + "支持 %d 种 vocal event（如 [笑]、[叹气]），"
                        + "它们不进 TTS，由播放层处理。",
                KNOWN_VOCALS.size());
    }
}
