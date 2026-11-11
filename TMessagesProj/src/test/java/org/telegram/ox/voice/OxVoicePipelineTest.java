package org.telegram.ox.voice;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * P6-1：8 段管线 + P6-2：托管 WebSocket + P6-4：语音消息 + P6-5：B/C 路径接口。
 *
 * <p>验收（P6-1）：真机能打通一次完整通话，可打断。
 * <p>验收（P6-2）：真机能收到流式音频并播放。
 * <p>验收（P6-4）：能发一条语音消息，内容过了 OutputGuard。
 * <p>验收（P6-5）：接口存在，注释写清限制。
 *
 * <p>纯 JVM 测不了真机音频，这里测**状态机与逻辑**。
 */
public class OxVoicePipelineTest {

    private static final long NOW = 1794355200000L;

    // ══════════ P6-1 8 段管线 ══════════

    // ── 1. 8 段定义 ──

    @Test
    public void eightStagesAreDefined() {
        // P6-1：8 段管线。
        assertEquals("应有 8 段", 8, OxVoiceCallSession.STAGES.size());
        assertEquals("第 1 段应是录音", OxVoiceCallSession.STAGE_RECORD,
                OxVoiceCallSession.STAGES.get(0));
        assertEquals("第 2 段应是 VAD", OxVoiceCallSession.STAGE_VAD,
                OxVoiceCallSession.STAGES.get(1));
        assertEquals("第 3 段应是 STT", OxVoiceCallSession.STAGE_STT,
                OxVoiceCallSession.STAGES.get(2));
        assertEquals("第 4 段应是 LLM", OxVoiceCallSession.STAGE_LLM,
                OxVoiceCallSession.STAGES.get(3));
        assertEquals("第 5 段应是切分", OxVoiceCallSession.STAGE_SEGMENT,
                OxVoiceCallSession.STAGES.get(4));
        assertEquals("第 6 段应是 TTS", OxVoiceCallSession.STAGE_TTS,
                OxVoiceCallSession.STAGES.get(5));
        assertEquals("第 7 段应是播放", OxVoiceCallSession.STAGE_PLAYBACK,
                OxVoiceCallSession.STAGES.get(6));
        assertEquals("第 8 段应是打断", OxVoiceCallSession.STAGE_INTERRUPT,
                OxVoiceCallSession.STAGES.get(7));
    }

    @Test
    public void stageLabelsAreChinese() {
        assertEquals("录音+回声消除",
                OxVoiceCallSession.stageLabel(OxVoiceCallSession.STAGE_RECORD));
        assertEquals("VAD", OxVoiceCallSession.stageLabel(OxVoiceCallSession.STAGE_VAD));
        assertEquals("流式STT", OxVoiceCallSession.stageLabel(OxVoiceCallSession.STAGE_STT));
        assertEquals("打断处理",
                OxVoiceCallSession.stageLabel(OxVoiceCallSession.STAGE_INTERRUPT));
    }

    // ── 2. 状态流转 ──

    @Test
    public void sessionStartsIdle() {
        OxVoiceCallSession s = new OxVoiceCallSession("a", "s1", NOW);
        assertEquals("初始应是 idle", OxVoiceCallSession.STATE_IDLE, s.state());
        assertEquals("初始段应是 0", 0, s.currentStage());
        assertEquals("初始打断数应是 0", 0, s.interruptCount());
    }

    @Test
    public void startListeningMovesToStage1() {
        OxVoiceCallSession s = new OxVoiceCallSession("a", "s1", NOW);
        s.startListening();
        assertEquals("应是 listening", OxVoiceCallSession.STATE_LISTENING, s.state());
        assertTrue("段应 ≥ 1", s.currentStage() >= 1);
    }

    @Test
    public void onSpeechEndMovesToStt() {
        OxVoiceCallSession s = new OxVoiceCallSession("a", "s1", NOW);
        s.startListening();
        s.onSpeechEnd(150);
        assertEquals("应是 transcribing", OxVoiceCallSession.STATE_TRANSCRIBING, s.state());
        assertEquals("段应是 3", 3, s.currentStage());
        assertEquals("应记 STT 耗时", 150L, s.latency().sttMs);
    }

    @Test
    public void onTranscriptMovesToGenerating() {
        OxVoiceCallSession s = new OxVoiceCallSession("a", "s1", NOW);
        s.startListening();
        s.onSpeechEnd(150);
        s.onTranscript("你好");
        assertEquals("应是 generating", OxVoiceCallSession.STATE_GENERATING, s.state());
        assertEquals("段应是 4", 4, s.currentStage());
        assertEquals("轮次应是 1", 1, s.turnCount());
    }

    @Test
    public void onLlmChunkSplitsSentences() {
        OxVoiceCallSession s = new OxVoiceCallSession("a", "s1", NOW);
        s.startListening();
        s.onSpeechEnd(100);
        s.onTranscript("你好");

        List<String> sentences = s.onLlmChunk("第一句。第二句。", 200);
        assertEquals("应切出 2 句", 2, sentences.size());
        assertEquals("第一句应是「第一句。」", "第一句。", sentences.get(0));
        assertEquals("第二句应是「第二句。」", "第二句。", sentences.get(1));
        assertEquals("应记 LLM 首 token", 200L, s.latency().llmFirstTokenMs);
    }

    @Test
    public void onLlmChunkKeepsIncompleteTail() {
        OxVoiceCallSession s = new OxVoiceCallSession("a", "s1", NOW);
        s.startListening();
        s.onSpeechEnd(100);
        s.onTranscript("你好");

        List<String> sentences = s.onLlmChunk("第一句。还没说完", 200);
        assertEquals("应切出 1 句", 1, sentences.size());
        assertEquals("尾巴应保留", "还没说完", s.pendingTail());
    }

    @Test
    public void onGenerationDoneFlushesTail() {
        OxVoiceCallSession s = new OxVoiceCallSession("a", "s1", NOW);
        s.startListening();
        s.onSpeechEnd(100);
        s.onTranscript("你好");
        s.onLlmChunk("第一句。尾巴", 200);

        s.onGenerationDone(300);
        assertEquals("尾巴应被播报", 2, s.spokenSentences().size());
        assertEquals("尾巴应清空", "", s.pendingTail());
    }

    @Test
    public void onGenerationDoneComputesE2e() {
        // P6-3：端到端 = STT + LLM首token + TTS首包 + 播放
        OxVoiceCallSession s = new OxVoiceCallSession("a", "s1", NOW);
        s.startListening();
        s.onSpeechEnd(100);
        s.onTranscript("你好");
        s.onLlmChunk("句子。", 200);
        s.onTtsFirstChunk(50);
        s.onGenerationDone(150);

        OxVoiceCallSession.Latency l = s.latency();
        assertEquals("STT 应 100", 100L, l.sttMs);
        assertEquals("LLM 应 200", 200L, l.llmFirstTokenMs);
        assertEquals("TTS 应 50", 50L, l.ttsFirstChunkMs);
        assertEquals("播放应 150", 150L, l.playbackMs);
        assertEquals("端到端应 500", 500L, l.e2eMs);
    }

    // ── 3. 打断（P6-1 核心）──

    @Test
    public void interruptStopsPlaybackAndGeneration() {
        // P6-1 核心：用户一说话就停播、清空缓冲、取消当前生成。
        OxVoiceCallSession s = new OxVoiceCallSession("a", "s1", NOW);
        FakeAudio audio = new FakeAudio();
        FakeTts tts = new FakeTts();
        FakeGenerator gen = new FakeGenerator();
        s.bind(audio, gen, tts);

        s.startListening();
        s.onSpeechEnd(100);
        s.onTranscript("你好");
        s.onLlmChunk("第一句。", 200);
        assertEquals("应在播报", OxVoiceCallSession.STATE_SPEAKING, s.state());

        boolean interrupted = s.interrupt();
        assertTrue("应能打断", interrupted);
        assertEquals("打断数应是 1", 1, s.interruptCount());
        assertTrue("应停播并清空缓冲", audio.stopPlaybackCalled);
        assertTrue("应停 TTS", tts.stopCalled);
        assertTrue("应取消生成", gen.handle.cancelled);
        assertEquals("打断后应回到 listening",
                OxVoiceCallSession.STATE_LISTENING, s.state());
    }

    @Test
    public void interruptClearsSentenceBuffer() {
        OxVoiceCallSession s = new OxVoiceCallSession("a", "s1", NOW);
        s.startListening();
        s.onSpeechEnd(100);
        s.onTranscript("你好");
        s.onLlmChunk("还没说完的尾巴", 200);
        assertEquals("应有尾巴", "还没说完的尾巴", s.pendingTail());

        s.interrupt();
        assertEquals("打断后尾巴应清空", "", s.pendingTail());
    }

    @Test
    public void interruptReturnsFalseWhenIdle() {
        OxVoiceCallSession s = new OxVoiceCallSession("a", "s1", NOW);
        assertFalse("空闲时打断应返回 false", s.interrupt());
        assertEquals("打断数不该增", 0, s.interruptCount());
    }

    @Test
    public void startListeningInterruptsSpeaking() {
        // 用户一说话就打断。
        OxVoiceCallSession s = new OxVoiceCallSession("a", "s1", NOW);
        FakeAudio audio = new FakeAudio();
        s.bind(audio, null, null);

        s.startListening();
        s.onSpeechEnd(100);
        s.onTranscript("你好");
        s.onLlmChunk("句子。", 200);
        assertEquals("应在播报", OxVoiceCallSession.STATE_SPEAKING, s.state());

        s.startListening();  // 用户又说话
        assertEquals("应被打断", 1, s.interruptCount());
        assertTrue("应停播", audio.stopPlaybackCalled);
    }

    // ── 4. 按句切分 ──

    @Test
    public void splitSentencesHandlesChinese() {
        List<String> out = OxVoiceCallSession.splitSentences("第一句。第二句！第三句？");
        assertEquals("应切 3 句", 3, out.size());
        assertEquals("第一句", "第一句。", out.get(0));
        assertEquals("第二句", "第二句！", out.get(1));
        assertEquals("第三句", "第三句？", out.get(2));
    }

    @Test
    public void splitSentencesHandlesEnglish() {
        List<String> out = OxVoiceCallSession.splitSentences("Hello. World! Test?");
        assertEquals("应切 3 句", 3, out.size());
    }

    @Test
    public void splitSentencesKeepsTail() {
        List<String> out = OxVoiceCallSession.splitSentences("第一句。尾巴");
        assertEquals("应切 2 段", 2, out.size());
        assertEquals("尾巴应保留", "尾巴", out.get(1));
    }

    @Test
    public void splitSentencesHandlesEmpty() {
        assertTrue("null 应返回空", OxVoiceCallSession.splitSentences(null).isEmpty());
        assertTrue("空串应返回空", OxVoiceCallSession.splitSentences("").isEmpty());
    }

    // ── 5. 落库 ──

    @Test
    public void sessionRowHasAllFields() {
        OxVoiceCallSession s = new OxVoiceCallSession("a", "s1", NOW);
        s.startListening();
        s.onSpeechEnd(100);
        s.onTranscript("你好");
        s.onLlmChunk("句子。", 200);
        s.onTtsFirstChunk(50);
        s.onGenerationDone(150);

        org.json.JSONObject row = s.toSessionRow(NOW + 1000, OxBreezeTtsClient.PATH_A);
        assertEquals("agent_id 应正确", "a", row.optString("agent_id"));
        assertEquals("session_id 应正确", "s1", row.optString("session_id"));
        assertEquals("stt_ms 应正确", 100L, row.optLong("stt_ms"));
        assertEquals("llm_first_token_ms 应正确", 200L, row.optLong("llm_first_token_ms"));
        assertEquals("tts_first_chunk_ms 应正确", 50L, row.optLong("tts_first_chunk_ms"));
        assertEquals("playback_ms 应正确", 150L, row.optLong("playback_ms"));
        assertEquals("e2e_ms 应正确", 500L, row.optLong("e2e_ms"));
        assertEquals("path 应正确", "A", row.optString("path"));
    }

    @Test
    public void summaryIsReadable() {
        OxVoiceCallSession s = new OxVoiceCallSession("a", "s1", NOW);
        String summary = s.toSummary();
        assertTrue("应含会话 id", summary.contains("s1"));
        assertTrue("应含状态", summary.contains("状态"));
        assertTrue("应含段", summary.contains("/8"));
    }

    // ══════════ P6-2 托管 WebSocket ══════════

    // ── 6. 配置校验 ──

    @Test
    public void configRequiresApiKey() {
        OxBreezeTtsClient.Config c = new OxBreezeTtsClient.Config();
        assertFalse("空 Key 不该有", c.hasKey());
        String err = c.validate();
        assertNotNull("空 Key 应报错", err);
        assertTrue("错误应提到 Key", err.contains("API Key"));
    }

    @Test
    public void configRejectsShortKey() {
        OxBreezeTtsClient.Config c = new OxBreezeTtsClient.Config("abc");
        String err = c.validate();
        assertNotNull("短 Key 应报错", err);
        assertTrue("错误应提到太短", err.contains("太短"));
    }

    @Test
    public void configAcceptsValidKey() {
        OxBreezeTtsClient.Config c = new OxBreezeTtsClient.Config("sk-1234567890abcdef");
        c.endpoint = "wss://test.example.invalid/v1/stream";  // 测试用假端点
        assertNull("合法 Key 应通过", c.validate());
    }

    @Test
    public void configRejectsEmptyEndpoint() {
        // 端点默认空串——必须用户自填，不能预置假地址
        OxBreezeTtsClient.Config c = new OxBreezeTtsClient.Config("sk-1234567890abcdef");
        String err = c.validate();
        assertNotNull("空端点应报错", err);
        assertTrue("错误应提到端点", err.contains("端点"));
    }

    @Test
    public void defaultEndpointIsEmptyNotFake() {
        // 原来写的是 wss://breezett2.example.com/... —— example.com 永远解析不到
        assertEquals("默认端点应是空串", "", OxBreezeTtsClient.WS_ENDPOINT);
        assertFalse("不该含 example.com",
                OxBreezeTtsClient.WS_ENDPOINT.contains("example.com"));
    }

    @Test
    public void endpointMissingHintIsUseful() {
        String hint = OxBreezeTtsClient.ENDPOINT_MISSING_HINT;
        assertTrue("应提到端点未填", hint.contains("端点未填"));
        assertTrue("应告诉用户去哪找", hint.contains("服务商"));
        assertTrue("应说明不预置", hint.contains("不预置"));
    }

    @Test
    public void configDoesNotExportApiKey() {
        // P6-2：API Key 用户自填、本地保存——不该进 JSON 导出。
        OxBreezeTtsClient.Config c = new OxBreezeTtsClient.Config("sk-secret-key-12345");
        org.json.JSONObject json = c.toJson();
        assertFalse("JSON 不该含 Key", json.has("api_key"));
        assertFalse("JSON 值里不该有 Key", json.toString().contains("sk-secret"));
    }

    @Test
    public void configFromJsonHasNoKey() {
        // 从 JSON 导入的配置没有 Key——必须用户手动填。
        OxBreezeTtsClient.Config c = OxBreezeTtsClient.Config.fromJson(
                new org.json.JSONObject());
        assertFalse("导入后不该有 Key", c.hasKey());
    }

    // ── 7. 单并发与 409 ──

    @Test
    public void busy409RetriesAndSucceeds() {
        // P6-2：处理 409 忙碌——退避重试。
        OxBreezeTtsClient.Config c = new OxBreezeTtsClient.Config("sk-1234567890abcdef");
        c.endpoint = "wss://test.example.invalid/v1/stream";  // 测试用假端点
        final int[] calls = {0};
        OxBreezeTtsClient.Transport t = (cfg, text) -> {
            calls[0]++;
            if (calls[0] <= 2) {
                return new OxBreezeTtsClient.Response(409, 0, 0, 0);  // 忙碌
            }
            return new OxBreezeTtsClient.Response(200, 10, 4800, 120);
        };

        OxBreezeTtsClient.Client client = OxBreezeTtsClient.newClient(c, t);
        OxBreezeTtsClient.Result r = client.synthesize("测试");

        assertTrue("重试后应成功", r.ok);
        assertEquals("应重试 2 次", 2, r.retries);
        assertEquals("应收到 10 包", 10, r.chunks);
        assertEquals("首包应 120ms", 120L, r.firstChunkMs);
    }

    @Test
    public void busy409GivesUpAfterMaxRetry() {
        OxBreezeTtsClient.Config c = new OxBreezeTtsClient.Config("sk-1234567890abcdef");
        c.endpoint = "wss://test.example.invalid/v1/stream";  // 测试用假端点
        OxBreezeTtsClient.Transport t = (cfg, text) ->
                new OxBreezeTtsClient.Response(409, 0, 0, 0);

        OxBreezeTtsClient.Client client = OxBreezeTtsClient.newClient(c, t);
        OxBreezeTtsClient.Result r = client.synthesize("测试");

        assertFalse("一直忙碌应失败", r.ok);
        assertEquals("应重试到上限", OxBreezeTtsClient.BUSY_MAX_RETRY, r.retries);
        assertTrue("错误应提到忙碌", r.error.contains("忙碌"));
    }

    @Test
    public void busyMaxRetryIsThree() {
        assertEquals("最多重试 3 次", 3, OxBreezeTtsClient.BUSY_MAX_RETRY);
    }

    @Test
    public void httpErrorFails() {
        OxBreezeTtsClient.Config c = new OxBreezeTtsClient.Config("sk-1234567890abcdef");
        c.endpoint = "wss://test.example.invalid/v1/stream";  // 测试用假端点
        OxBreezeTtsClient.Transport t = (cfg, text) ->
                new OxBreezeTtsClient.Response(500, 0, 0, 0);

        OxBreezeTtsClient.Client client = OxBreezeTtsClient.newClient(c, t);
        OxBreezeTtsClient.Result r = client.synthesize("测试");
        assertFalse("500 应失败", r.ok);
        assertTrue("错误应含状态码", r.error.contains("500"));
    }

    @Test
    public void transportExceptionFails() {
        OxBreezeTtsClient.Config c = new OxBreezeTtsClient.Config("sk-1234567890abcdef");
        c.endpoint = "wss://test.example.invalid/v1/stream";  // 测试用假端点
        OxBreezeTtsClient.Transport t = (cfg, text) -> {
            throw new java.io.IOException("网络断了");
        };
        OxBreezeTtsClient.Client client = OxBreezeTtsClient.newClient(c, t);
        OxBreezeTtsClient.Result r = client.synthesize("测试");
        assertFalse("异常应失败", r.ok);
        assertTrue("错误应含原因", r.error.contains("网络断了"));
    }

    @Test
    public void noTransportFails() {
        OxBreezeTtsClient.Config c = new OxBreezeTtsClient.Config("sk-1234567890abcdef");
        c.endpoint = "wss://test.example.invalid/v1/stream";  // 测试用假端点
        OxBreezeTtsClient.Client client = OxBreezeTtsClient.newClient(c, null);
        OxBreezeTtsClient.Result r = client.synthesize("测试");
        assertFalse("没传输层应失败", r.ok);
    }

    @Test
    public void invalidConfigFailsBeforeNetwork() {
        OxBreezeTtsClient.Config c = new OxBreezeTtsClient.Config();  // 没 Key
        final boolean[] called = {false};
        OxBreezeTtsClient.Transport t = (cfg, text) -> {
            called[0] = true;
            return new OxBreezeTtsClient.Response(200, 1, 100, 10);
        };
        OxBreezeTtsClient.Client client = OxBreezeTtsClient.newClient(c, t);
        OxBreezeTtsClient.Result r = client.synthesize("测试");

        assertFalse("没 Key 应失败", r.ok);
        assertFalse("不该发网络请求", called[0]);
    }

    // ── 8. 定价说明 ──

    @Test
    public void pricingNoticeMentionsProviderDecides() {
        // P6-2：界面说明定价与条款由服务商决定。
        String notice = OxBreezeTtsClient.PRICING_NOTICE;
        assertTrue("应提到定价由服务商决定", notice.contains("定价"));
        assertTrue("应提到服务条款", notice.contains("条款"));
        assertTrue("应提到 Key 本地保存", notice.contains("本地") || notice.contains("私有设置"));
        assertTrue("应提到不上传", notice.contains("不会上传"));
    }

    @Test
    public void concurrencyNoticeExplains409() {
        String notice = OxBreezeTtsClient.CONCURRENCY_NOTICE;
        assertTrue("应提到单并发", notice.contains("单并发") || notice.contains("一个合成请求"));
        assertTrue("应提到 409", notice.contains("409"));
        assertTrue("应提到重试", notice.contains("重试"));
    }

    // ══════════ P6-4 语音消息 ══════════

    // ── 9. OutputGuard 先行 ──

    @Test
    public void voiceMessageGoesThroughGuard() {
        // P6-4 核心：文本先过 OutputGuard 再进 TTS。
        final boolean[] ttsCalled = {false};
        OxVoiceMessageSender.SendResult r = OxVoiceMessageSender.send(
                "被拦的内容",
                text -> true,  // Guard 说拦
                text -> { ttsCalled[0] = true; return 4800; });

        assertFalse("应失败", r.ok);
        assertTrue("应标记被拦", r.blocked);
        assertFalse("被拦时不该调 TTS", ttsCalled[0]);
    }

    @Test
    public void voiceMessagePassesGuardThenTts() {
        OxVoiceMessageSender.SendResult r = OxVoiceMessageSender.send(
                "正常内容",
                text -> false,  // Guard 放行
                text -> 4800);

        assertTrue("应成功", r.ok);
        assertFalse("不该被拦", r.blocked);
        assertEquals("应有音频", 4800L, r.audioBytes);
    }

    @Test
    public void guardSeesOriginalTextWithVocals() {
        // Guard 判原文（含 vocal events），不判剥离后的。
        final String[] seen = {null};
        OxVoiceMessageSender.send(
                "好开心[笑]",
                text -> { seen[0] = text; return false; },
                text -> 4800);
        assertNotNull("Guard 应被调用", seen[0]);
        assertTrue("Guard 应看到 vocal event", seen[0].contains("[笑]"));
    }

    // ── 10. vocal events ──

    @Test
    public void stripsKnownVocalEvents() {
        List<String> vocals = new ArrayList<>();
        String out = OxVoiceMessageSender.stripVocalEvents("好开心[笑]真的", vocals);
        assertEquals("应剥离标记", "好开心真的", out);
        assertEquals("应识别 1 个", 1, vocals.size());
        assertEquals("应是「笑」", "笑", vocals.get(0));
    }

    @Test
    public void keepsUnknownBrackets() {
        // 不认识的方括号内容原样保留——可能是正常文本。
        List<String> vocals = new ArrayList<>();
        String out = OxVoiceMessageSender.stripVocalEvents("见[附录A]", vocals);
        assertEquals("应保留未知括号", "见[附录A]", out);
        assertTrue("不该识别为 vocal", vocals.isEmpty());
    }

    @Test
    public void extractsMultipleVocals() {
        List<String> vocals = OxVoiceMessageSender.extractVocalEvents(
                "[笑]你好[叹气]再见");
        assertEquals("应识别 2 个", 2, vocals.size());
        assertEquals("第一个是笑", "笑", vocals.get(0));
        assertEquals("第二个是叹气", "叹气", vocals.get(1));
    }

    @Test
    public void knownVocalsAreDefined() {
        assertTrue("应含笑", OxVoiceMessageSender.knownVocals().contains("笑"));
        assertTrue("应含叹气", OxVoiceMessageSender.knownVocals().contains("叹气"));
        assertTrue("应含停顿", OxVoiceMessageSender.knownVocals().contains("停顿"));
    }

    @Test
    public void isKnownVocalWorks() {
        assertTrue("笑是已知", OxVoiceMessageSender.isKnownVocal("笑"));
        assertFalse("未知不是", OxVoiceMessageSender.isKnownVocal("附录A"));
        assertFalse("null 不是", OxVoiceMessageSender.isKnownVocal(null));
    }

    @Test
    public void sendResultCarriesVocals() {
        OxVoiceMessageSender.SendResult r = OxVoiceMessageSender.send(
                "好开心[笑]",
                text -> false,
                text -> 4800);
        assertTrue("应成功", r.ok);
        assertEquals("应带 1 个 vocal", 1, r.vocals.size());
        assertEquals("TTS 文本应已剥离", "好开心", r.ttsText);
    }

    @Test
    public void emptyAfterStripFails() {
        OxVoiceMessageSender.SendResult r = OxVoiceMessageSender.send(
                "[笑]",
                text -> false,
                text -> 4800);
        assertFalse("只剩 vocal 应失败", r.ok);
        assertTrue("原因应提到没内容", r.reason.contains("没有可合成"));
    }

    @Test
    public void sendHandlesEmptyText() {
        OxVoiceMessageSender.SendResult r = OxVoiceMessageSender.send(
                "", null, null);
        assertFalse("空文本应失败", r.ok);
    }

    @Test
    public void sendHandlesTtsFailure() {
        OxVoiceMessageSender.SendResult r = OxVoiceMessageSender.send(
                "内容", text -> false, text -> -1);
        assertFalse("TTS 失败应报错", r.ok);
        assertTrue("原因应提到 0 字节", r.reason.contains("0 字节"));
    }

    @Test
    public void noticeExplainsGuard() {
        String notice = OxVoiceMessageSender.noticeText();
        assertTrue("应提到 OutputGuard", notice.contains("OutputGuard"));
        assertTrue("应提到被拦不合成", notice.contains("不会送去合成"));
    }

    // ══════════ P6-5 B/C 路径接口 ══════════

    // ── 11. 三条路径 ──

    @Test
    public void threePathsAreDefined() {
        // P6-5：B/C 路径只留接口。
        List<OxBreezeTtsClient.PathInfo> paths = OxBreezeTtsClient.paths();
        assertEquals("应有 3 条路径", 3, paths.size());
        assertEquals("第一条是 A", OxBreezeTtsClient.PATH_A, paths.get(0).path);
        assertEquals("第二条是 B", OxBreezeTtsClient.PATH_B, paths.get(1).path);
        assertEquals("第三条是 C", OxBreezeTtsClient.PATH_C, paths.get(2).path);
    }

    @Test
    public void onlyPathAIsUsable() {
        assertTrue("A 应可用", OxBreezeTtsClient.isPathUsable(OxBreezeTtsClient.PATH_A));
        assertFalse("B 不可用", OxBreezeTtsClient.isPathUsable(OxBreezeTtsClient.PATH_B));
        assertFalse("C 不可用", OxBreezeTtsClient.isPathUsable(OxBreezeTtsClient.PATH_C));
    }

    @Test
    public void pathBExplainsResearchOnly() {
        // P6-5：B 路径注明「研究与非商业使用」。
        OxBreezeTtsClient.PathInfo b = OxBreezeTtsClient.pathInfo(OxBreezeTtsClient.PATH_B);
        assertNotNull("应有 B", b);
        assertTrue("说明应提到研究", b.limitation.contains("研究"));
        assertTrue("说明应提到非商业", b.limitation.contains("非商业"));
        assertTrue("说明应提到未实现", b.limitation.contains("未实现"));
    }

    @Test
    public void pathCExplainsNotVerified() {
        // P6-5：C 路径注明「未真机实测前不得宣称可用」。
        OxBreezeTtsClient.PathInfo c = OxBreezeTtsClient.pathInfo(OxBreezeTtsClient.PATH_C);
        assertNotNull("应有 C", c);
        assertTrue("说明应提到未实测", c.limitation.contains("未真机实测"));
        assertTrue("说明应提到不得宣称", c.limitation.contains("不得宣称"));
    }

    @Test
    public void offlinePathRequiresMoreThan8Gb() {
        // P6-5：8GB 及以下机型默认不启用 C。
        assertEquals("门槛应是 8GB", 8, OxBreezeTtsClient.OFFLINE_MIN_RAM_GB);

        assertFalse("4GB 不该启用", OxBreezeTtsClient.canUseOfflinePath(4));
        assertFalse("8GB 不该启用（含）", OxBreezeTtsClient.canUseOfflinePath(8));
        assertTrue("12GB 应启用", OxBreezeTtsClient.canUseOfflinePath(12));
    }

    @Test
    public void pathInfoHandlesUnknown() {
        assertNull("未知路径应返回 null",
                OxBreezeTtsClient.pathInfo("Z"));
        assertNull("null 应返回 null", OxBreezeTtsClient.pathInfo(null));
    }

    @Test
    public void pathInfoSerializesToJson() {
        OxBreezeTtsClient.PathInfo a = OxBreezeTtsClient.pathInfo(OxBreezeTtsClient.PATH_A);
        org.json.JSONObject o = a.toJson();
        assertEquals("path 应正确", "A", o.optString("path"));
        assertTrue("usable 应 true", o.optBoolean("usable"));
    }

    // ══════════ P6-3 延迟目标 ══════════

    @Test
    public void latencyTargetsAreCorrect() {
        OxVoiceCallSession.Latency l = new OxVoiceCallSession.Latency();
        l.e2eMs = 400;
        assertTrue("400ms 应优秀", l.isExcellent());
        assertTrue("400ms 应达标", l.meetsTarget());

        l.e2eMs = 700;
        assertFalse("700ms 不该优秀", l.isExcellent());
        assertTrue("700ms 应达标", l.meetsTarget());

        l.e2eMs = 900;
        assertFalse("900ms 不该达标", l.meetsTarget());
    }

    @Test
    public void latencyLogLineIsReadable() {
        OxVoiceCallSession.Latency l = new OxVoiceCallSession.Latency();
        l.sttMs = 100;
        l.llmFirstTokenMs = 200;
        l.ttsFirstChunkMs = 50;
        l.playbackMs = 150;
        l.e2eMs = 450;  // 严格 < 500 才算优秀
        String line = l.toLogLine();
        assertTrue("应含 STT", line.contains("STT"));
        assertTrue("应含端到端", line.contains("端到端"));
        assertTrue("应标优秀", line.contains("优秀"));
    }

    @Test
    public void latencyTargetTextIsCorrect() {
        String text = OxVoiceCallSession.latencyTargetText();
        assertTrue("应含 800ms", text.contains("800ms"));
        assertTrue("应含 500ms", text.contains("500ms"));
    }

    // ── 辅助假实现 ──

    private static class FakeAudio implements OxVoiceCallSession.AudioIo {
        boolean startCalled, stopCalled, stopPlaybackCalled;
        @Override public void startRecording() { startCalled = true; }
        @Override public void stopRecording() { stopCalled = true; }
        @Override public void stopPlaybackAndFlush() { stopPlaybackCalled = true; }
    }

    private static class FakeTts implements OxVoiceCallSession.Tts {
        boolean stopCalled;
        final List<String> spoken = new ArrayList<>();
        @Override public void speak(String text) { spoken.add(text); }
        @Override public void stop() { stopCalled = true; }
    }

    private static class FakeGenerator implements OxVoiceCallSession.Generator {
        final FakeHandle handle = new FakeHandle();
        @Override public Handle generate(String prompt) { return handle; }
        static class FakeHandle implements Handle {
            boolean cancelled;
            @Override public void cancel() { cancelled = true; }
            @Override public boolean isCancelled() { return cancelled; }
        }
    }
}
