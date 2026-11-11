package org.telegram.ox.provider;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.List;
import java.util.Map;

/**
 * L-06：provider 抽象。
 *
 * <p>原来只有一个兼容 OpenAI 的 {@code OxModelHub}，加新协议要改调用方。
 * 抽成接口之后：加 provider 只加一个实现 + 注册一行，调用方不动。
 *
 * <p><b>竞品参考</b>：
 * <ul>
 *   <li>Chatbox：{@code ProviderSettingsSchema} + {@code apiStyle} 区分
 *       {@code openai} / {@code openai-responses} / {@code claude} / {@code gemini}</li>
 *   <li>Kelivo：{@code provider_rows.payload} 是 JSON，{@code Provider Type} 字段区分</li>
 *   <li>RikkaHub：{@code Provider} 接口 + 多个实现</li>
 * </ul>
 *
 * <p>这个接口只做<b>协议差异</b>（URL 拼法、请求体格式、响应解析、鉴权头），
 * 不做网络传输——传输层由 {@code OxModelHub} 统一处理，避免每个 provider
 * 各写一套超时/重试/取消逻辑。
 */
public interface Provider {

    /** provider 的稳定 id，用于注册表和持久化。 */
    @NonNull
    String id();

    /** 人类可读名字。 */
    @NonNull
    String displayName();

    /**
     * 拼出 chat 请求的完整 URL。
     *
     * @param baseUrl 用户填的 base URL（可能带或不带尾斜杠）
     */
    @NonNull
    String chatUrl(@NonNull String baseUrl);

    /**
     * 构造 chat 请求体。
     *
     * @param messages   消息数组（OpenAI 格式，由调用方统一准备）
     * @param model      模型名
     * @param withTools  是否带工具
     * @param tools      工具数组（已按 OpenAI function 格式准备），可为 null
     * @param extraBody  用户自定义的额外字段，可为 null
     */
    @NonNull
    JSONObject buildChatBody(@NonNull JSONArray messages,
                             @NonNull String model,
                             boolean withTools,
                             @Nullable JSONArray tools,
                             @Nullable JSONObject extraBody);

    /**
     * 解析非流式响应，取出正文和工具调用。
     *
     * @param body 服务器返回的原始 JSON
     */
    @NonNull
    ChatResult parseChatResponse(@NonNull JSONObject body);

    /**
     * 解析流式响应的一行（SSE data 行）。
     *
     * @param data SSE 的 {@code data:} 后面那段；{@code [DONE]} 由调用方处理
     * @return 增量文本；没有增量返回 null
     */
    @Nullable
    String parseStreamLine(@NonNull String data);

    /**
     * 从流式响应的一行里取工具调用（有些协议在流末尾一次性给）。
     *
     * @return 工具调用列表；没有返回空
     */
    @NonNull
    List<ToolCall> parseStreamToolCalls(@NonNull String data);

    /**
     * 构造鉴权头。
     *
     * @param apiKey      密钥
     * @param authType    鉴权方式：{@code bearer} / {@code header} / {@code custom} / {@code none}
     * @param headerName  自定义头名（{@code header} / {@code custom} 时用）
     * @param customHeaders 自定义头（可为 null）
     */
    @NonNull
    Map<String, String> buildAuthHeaders(@NonNull String apiKey,
                                         @NonNull String authType,
                                         @Nullable String headerName,
                                         @Nullable JSONObject customHeaders);

    /** 一次 chat 的结果。 */
    final class ChatResult {
        @NonNull public String content = "";
        @NonNull public final List<ToolCall> toolCalls = new java.util.ArrayList<>();

        public boolean hasToolCalls() {
            return !toolCalls.isEmpty();
        }
    }

    /** 一次工具调用。 */
    final class ToolCall {
        @NonNull public String id = "";
        @NonNull public String name = "";
        /** JSON 字符串，可能是 "{}"。 */
        @NonNull public String arguments = "{}";
    }
}
