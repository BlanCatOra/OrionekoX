package org.telegram.ox.voice;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;

/**
 * P6-1：语音通话会话——8 段管线。
 *
 * <p><b>8 段</b>（P6-1 明确）：
 * <ol>
 *   <li>录音 + 回声消除</li>
 *   <li>VAD（语音活动检测）</li>
 *   <li>流式 STT</li>
 *   <li>LLM 生成</li>
 *   <li>按句切分</li>
 *   <li>流式 TTS</li>
 *   <li>AudioTrack 播放</li>
 *   <li>打断处理</li>
 * </ol>
 *
 * <p><b>为什么把状态机抽出来</b>：{@code AudioRecord} / {@code AudioTrack} /
 * WebSocket 都是 Android 框架或网络依赖，纯 JVM 测不了。这个类只管
 * <b>状态流转和打断逻辑</b>，音频 IO 由调用方注入。
 *
 * <p><b>打断</b>（P6-1 明确）：用户一说话就
 * <b>停播 + 清空缓冲 + 取消当前生成</b>。
 */
public final class OxVoiceCallSession {

    /** 段名：录音。 */
    public static final String STAGE_RECORD = "record";
    /** 段名：VAD。 */
    public static final String STAGE_VAD = "vad";
    /** 段名：STT。 */
    public static final String STAGE_STT = "stt";
    /** 段名：LLM。 */
    public static final String STAGE_LLM = "llm";
    /** 段名：切句。 */
    public static final String STAGE_SEGMENT = "segment";
    /** 段名：TTS。 */
    public static final String STAGE_TTS = "tts";
    /** 段名：播放。 */
    public static final String STAGE_PLAYBACK = "playback";
    /** 段名：打断。 */
    public static final String STAGE_INTERRUPT = "interrupt";

    /** 8 段固定顺序。 */
    @NonNull
    public static final List<String> STAGES = Collections.unmodifiableList(
            java.util.Arrays.asList(STAGE_RECORD, STAGE_VAD, STAGE_STT, STAGE_LLM,
                    STAGE_SEGMENT, STAGE_TTS, STAGE_PLAYBACK, STAGE_INTERRUPT));

    /** 状态：空闲。 */
    public static final String STATE_IDLE = "idle";
    /** 状态：录音中。 */
    public static final String STATE_LISTENING = "listening";
    /** 状态：识别中。 */
    public static final String STATE_TRANSCRIBING = "transcribing";
    /** 状态：生成中。 */
    public static final String STATE_GENERATING = "generating";
    /** 状态：播报中。 */
    public static final String STATE_SPEAKING = "speaking";
    /** 状态：已结束。 */
    public static final String STATE_ENDED = "ended";
    /** 状态：出错。 */
    public static final String STATE_ERROR = "error";

    /** 句末标点（按句切分用）。 */
    private static final String SENTENCE_ENDS = "。！？.!?\n";

    /** 一次分段延迟记录。 */
    public static final class Latency {
        /** STT 耗时（毫秒）。 */
        public long sttMs;
        /** LLM 首 token 耗时（毫秒）。 */
        public long llmFirstTokenMs;
        /** TTS 首包耗时（毫秒）。 */
        public long ttsFirstChunkMs;
        /** 播放耗时（毫秒）。 */
        public long playbackMs;
        /** 端到端（毫秒）。 */
        public long e2eMs;

        /** 达标吗（< 800ms）。 */
        public boolean meetsTarget() {
            return e2eMs > 0 && e2eMs < 800;
        }

        /** 优秀吗（< 500ms）。 */
        public boolean isExcellent() {
            return e2eMs > 0 && e2eMs < 500;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("stt_ms", sttMs);
                o.put("llm_first_token_ms", llmFirstTokenMs);
                o.put("tts_first_chunk_ms", ttsFirstChunkMs);
                o.put("playback_ms", playbackMs);
                o.put("e2e_ms", e2eMs);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @NonNull
        public String toLogLine() {
            return "STT " + sttMs + "ms / LLM首token " + llmFirstTokenMs
                    + "ms / TTS首包 " + ttsFirstChunkMs + "ms / 播放 " + playbackMs
                    + "ms / 端到端 " + e2eMs + "ms"
                    + (isExcellent() ? " ✓优秀" : (meetsTarget() ? " ✓达标" : " ✗超标"));
        }
    }

    /** 音频 IO 接口（调用方注入，测试用假实现）。 */
    public interface AudioIo {
        /** 开始录音（含回声消除）。 */
        void startRecording();
        /** 停止录音。 */
        void stopRecording();
        /** 停止播放并清空播放缓冲。 */
        void stopPlaybackAndFlush();
    }

    /** 生成器接口（LLM）。 */
    public interface Generator {
        /** 开始生成，返回一个可取消的句柄。 */
        @NonNull Handle generate(@NonNull String prompt);
        /** 生成句柄。 */
        interface Handle {
            /** 取消生成。 */
            void cancel();
            /** 已取消吗。 */
            boolean isCancelled();
        }
    }

    /** TTS 接口。 */
    public interface Tts {
        /** 开始合成。 */
        void speak(@NonNull String text);
        /** 停止合成。 */
        void stop();
    }

    // ---------- 会话状态 ----------

    @NonNull private final String agentId;
    @NonNull private final String sessionId;
    private final long startedAt;

    @NonNull private String state = STATE_IDLE;
    /** 当前走到第几段（1-8）。 */
    private int currentStage;
    /** 打断次数。 */
    private int interruptCount;
    /** 轮次数。 */
    private int turnCount;
    /** 已播报的句子。 */
    @NonNull private final List<String> spokenSentences = new ArrayList<>();
    /** 待播报的句子缓冲。 */
    @NonNull private final StringBuilder sentenceBuffer = new StringBuilder();
    /** 分段延迟。 */
    @NonNull private final Latency latency = new Latency();
    /** 错误信息。 */
    @NonNull private String error = "";

    @Nullable private Generator.Handle currentGeneration;
    @Nullable private AudioIo audio;
    @Nullable private Tts tts;
    @Nullable private Generator generator;

    public OxVoiceCallSession(@NonNull String agentId, @NonNull String sessionId,
                              long startedAt) {
        this.agentId = agentId;
        this.sessionId = sessionId;
        this.startedAt = startedAt;
    }

    /** 注入依赖。 */
    public void bind(@Nullable AudioIo audio, @Nullable Generator generator,
                     @Nullable Tts tts) {
        this.audio = audio;
        this.generator = generator;
        this.tts = tts;
    }

    // ---------- 8 段流转 ----------

    /**
     * 段 1-2：开始录音 + VAD。
     *
     * <p>用户开始说话。
     */
    public void startListening() {
        if (STATE_ENDED.equals(state)) return;
        // 如果正在播报 → 先打断
        if (STATE_SPEAKING.equals(state)) {
            interrupt();
        }
        currentStage = 1;
        state = STATE_LISTENING;
        if (audio != null) {
            try {
                audio.startRecording();
            } catch (Throwable t) {
                fail("录音启动失败：" + t.getMessage());
            }
        }
        currentStage = 2;  // VAD 在录音流里跑
    }

    /**
     * 段 3：VAD 检测到语音结束 → 转 STT。
     *
     * @param sttMs STT 耗时（毫秒）
     */
    public void onSpeechEnd(long sttMs) {
        if (!STATE_LISTENING.equals(state)) return;
        currentStage = 3;
        state = STATE_TRANSCRIBING;
        latency.sttMs = Math.max(0, sttMs);
        if (audio != null) {
            try {
                audio.stopRecording();
            } catch (Throwable ignored) {
                // 停不掉也没办法
            }
        }
    }

    /**
     * 段 4：STT 出结果 → 开始 LLM 生成。
     *
     * @param prompt 识别出的文本
     */
    public void onTranscript(@NonNull String prompt) {
        if (!STATE_TRANSCRIBING.equals(state)) return;
        currentStage = 4;
        state = STATE_GENERATING;
        turnCount++;
        sentenceBuffer.setLength(0);
        if (generator != null) {
            try {
                currentGeneration = generator.generate(prompt);
            } catch (Throwable t) {
                fail("生成启动失败：" + t.getMessage());
            }
        }
    }

    /**
     * 段 4-5：收到 LLM 的一个 token 片段 → 按句切分。
     *
     * <p>遇到句末标点就切一句出来，交给 TTS。
     *
     * @param chunk 片段
     * @param llmFirstTokenMs LLM 首 token 耗时（只在第一次传，之后传 0）
     * @return 切出来的完整句子（可能为空）
     */
    @NonNull
    public List<String> onLlmChunk(@Nullable String chunk, long llmFirstTokenMs) {
        List<String> out = new ArrayList<>();
        if (chunk == null || chunk.isEmpty()) return out;
        if (!STATE_GENERATING.equals(state)) return out;

        if (latency.llmFirstTokenMs == 0 && llmFirstTokenMs > 0) {
            latency.llmFirstTokenMs = llmFirstTokenMs;
        }

        sentenceBuffer.append(chunk);
        currentStage = 5;

        // 按句切分
        String buf = sentenceBuffer.toString();
        int start = 0;
        for (int i = 0; i < buf.length(); i++) {
            if (SENTENCE_ENDS.indexOf(buf.charAt(i)) >= 0) {
                String sentence = buf.substring(start, i + 1).trim();
                if (!sentence.isEmpty()) out.add(sentence);
                start = i + 1;
            }
        }
        // 保留未成句的尾巴
        sentenceBuffer.setLength(0);
        if (start < buf.length()) sentenceBuffer.append(buf.substring(start));

        // 切出来的句子交给 TTS。
        //
        // 注意：状态转换不该依赖 tts 是否存在——没注入 TTS 时也要进 SPEAKING，
        // 否则打断逻辑走不到。踩过这个坑：startListeningInterruptsSpeaking
        // 断言 expected speaking but was generating。
        if (!out.isEmpty()) {
            currentStage = 6;
            state = STATE_SPEAKING;
            for (String s : out) {
                if (tts != null) {
                    try {
                        tts.speak(s);
                    } catch (Throwable t) {
                        fail("TTS 失败：" + t.getMessage());
                        break;
                    }
                }
                spokenSentences.add(s);
            }
        }
        return out;
    }

    /**
     * 段 6-7：TTS 首包到达 → 开始播放。
     *
     * @param ttsFirstChunkMs TTS 首包耗时
     */
    public void onTtsFirstChunk(long ttsFirstChunkMs) {
        latency.ttsFirstChunkMs = Math.max(0, ttsFirstChunkMs);
        currentStage = 7;
        if (STATE_SPEAKING.equals(state)) {
            // 播放由 AudioTrack 负责，这里只记状态
        }
    }

    /**
     * 段 4 结束：LLM 生成完毕 → 把尾巴也切出来。
     *
     * @param playbackMs 播放耗时
     */
    public void onGenerationDone(long playbackMs) {
        // 尾巴成句。
        //
        // 同样：不管有没有 TTS，都要记进 spokenSentences——那是「已播报内容」
        // 的记录，不是「TTS 调用记录」。
        String tail = sentenceBuffer.toString().trim();
        if (!tail.isEmpty()) {
            if (tts != null) {
                try {
                    tts.speak(tail);
                } catch (Throwable ignored) {
                    // 忽略
                }
            }
            spokenSentences.add(tail);
            sentenceBuffer.setLength(0);
        }
        latency.playbackMs = Math.max(0, playbackMs);
        // 端到端 = STT + LLM首token + TTS首包 + 播放
        latency.e2eMs = latency.sttMs + latency.llmFirstTokenMs
                + latency.ttsFirstChunkMs + latency.playbackMs;
        state = STATE_LISTENING;
        currentStage = 1;
    }

    // ---------- 段 8：打断 ----------

    /**
     * 段 8：打断。
     *
     * <p>P6-1 明确：<b>停播 + 清空缓冲 + 取消当前生成</b>。
     *
     * @return 打断成功了吗（没在播报/生成时返回 false）
     */
    public boolean interrupt() {
        boolean wasActive = STATE_SPEAKING.equals(state)
                || STATE_GENERATING.equals(state)
                || STATE_TRANSCRIBING.equals(state);
        if (!wasActive) return false;

        currentStage = 8;
        interruptCount++;

        // 1. 停播 + 清空播放缓冲
        if (audio != null) {
            try {
                audio.stopPlaybackAndFlush();
            } catch (Throwable ignored) {
                // 忽略
            }
        }
        // 2. 停 TTS
        if (tts != null) {
            try {
                tts.stop();
            } catch (Throwable ignored) {
                // 忽略
            }
        }
        // 3. 取消当前生成
        if (currentGeneration != null) {
            try {
                currentGeneration.cancel();
            } catch (Throwable ignored) {
                // 忽略
            }
            currentGeneration = null;
        }
        // 4. 清空句子缓冲
        sentenceBuffer.setLength(0);

        state = STATE_LISTENING;
        currentStage = 1;
        return true;
    }

    /** 结束会话。 */
    public void end() {
        if (currentGeneration != null) {
            try {
                currentGeneration.cancel();
            } catch (Throwable ignored) {
                // 忽略
            }
            currentGeneration = null;
        }
        if (audio != null) {
            try {
                audio.stopRecording();
                audio.stopPlaybackAndFlush();
            } catch (Throwable ignored) {
                // 忽略
            }
        }
        state = STATE_ENDED;
    }

    /** 标记失败。 */
    private void fail(@NonNull String reason) {
        state = STATE_ERROR;
        error = reason;
    }

    // ---------- 查询 ----------

    @NonNull
    public String state() {
        return state;
    }

    public int currentStage() {
        return currentStage;
    }

    public int interruptCount() {
        return interruptCount;
    }

    public int turnCount() {
        return turnCount;
    }

    @NonNull
    public List<String> spokenSentences() {
        return Collections.unmodifiableList(spokenSentences);
    }

    @NonNull
    public Latency latency() {
        return latency;
    }

    @NonNull
    public String error() {
        return error;
    }

    @NonNull
    public String agentId() {
        return agentId;
    }

    @NonNull
    public String sessionId() {
        return sessionId;
    }

    public long startedAt() {
        return startedAt;
    }

    /** 待播报的尾巴（诊断用）。 */
    @NonNull
    public String pendingTail() {
        return sentenceBuffer.toString();
    }

    // ---------- 落库 ----------

    /**
     * 转成 {@code ox_voice_sessions} 的一行。
     */
    @NonNull
    public JSONObject toSessionRow(long endedAt, @NonNull String path) {
        JSONObject o = new JSONObject();
        try {
            o.put("agent_id", agentId);
            o.put("session_id", sessionId);
            o.put("started_at", startedAt);
            o.put("ended_at", endedAt);
            o.put("turn_count", turnCount);
            o.put("pipeline_state", state);
            o.put("error", error.isEmpty() ? null : error);
            o.put("stt_ms", latency.sttMs);
            o.put("llm_first_token_ms", latency.llmFirstTokenMs);
            o.put("tts_first_chunk_ms", latency.ttsFirstChunkMs);
            o.put("playback_ms", latency.playbackMs);
            o.put("e2e_ms", latency.e2eMs);
            o.put("path", path);
            o.put("interrupt_count", interruptCount);
        } catch (Exception ignored) {
            // key 都是常量
        }
        return o;
    }

    /** 状态摘要（日志用）。 */
    @NonNull
    public String toSummary() {
        return "会话 " + sessionId + " / 状态 " + state + " / 段 " + currentStage
                + "/8 / 轮次 " + turnCount + " / 打断 " + interruptCount
                + " / " + latency.toLogLine();
    }

    // ---------- 按句切分（工具） ----------

    /**
     * 把一段文本按句切分。
     *
     * <p>句末标点：{@code 。！？.!?\n}
     */
    @NonNull
    public static List<String> splitSentences(@Nullable String text) {
        List<String> out = new ArrayList<>();
        if (text == null || text.isEmpty()) return out;
        int start = 0;
        for (int i = 0; i < text.length(); i++) {
            if (SENTENCE_ENDS.indexOf(text.charAt(i)) >= 0) {
                String s = text.substring(start, i + 1).trim();
                if (!s.isEmpty()) out.add(s);
                start = i + 1;
            }
        }
        if (start < text.length()) {
            String tail = text.substring(start).trim();
            if (!tail.isEmpty()) out.add(tail);
        }
        return out;
    }

    /** 8 段列表（诊断用）。 */
    @NonNull
    public static List<String> stages() {
        return STAGES;
    }

    /** 段名转中文。 */
    @NonNull
    public static String stageLabel(@Nullable String stage) {
        if (stage == null) return "";
        switch (stage) {
            case STAGE_RECORD: return "录音+回声消除";
            case STAGE_VAD: return "VAD";
            case STAGE_STT: return "流式STT";
            case STAGE_LLM: return "LLM生成";
            case STAGE_SEGMENT: return "按句切分";
            case STAGE_TTS: return "流式TTS";
            case STAGE_PLAYBACK: return "播放";
            case STAGE_INTERRUPT: return "打断处理";
            default: return stage;
        }
    }

    /** 延迟目标的文字说明。 */
    @NonNull
    public static String latencyTargetText() {
        return String.format(Locale.US,
                "端到端目标 < 800ms，优秀 < 500ms（P6-3）");
    }
}
