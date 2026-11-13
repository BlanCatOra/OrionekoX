package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * LIVE07 / M4.19 / M5.5 / 04-开发要求 §6：模型请求与会话错误的分类、人话原因建议与敏感凭据脱敏器。
 *
 * <p>区分八类可恢复故障：离线回显未配置、鉴权失败(401/403)、地址/端点错误(404/DNS/端口)、
 * 模型不存在、参数/能力不支持(如 xhigh/tools/超长上下文 400/422)、限流或额度不足(402/429)、
 * 上游服务故障(5xx)、网络超时或断连。同时对原始 HTTP/JSON 做严格密钥脱敏。
 */
public final class OxModelErrorClassifier {

    public enum Kind {
        UNCONFIGURED,
        AUTH_FAILED,
        MODEL_NOT_FOUND,
        CAPABILITY_UNSUPPORTED,
        QUOTA_OR_RATE_LIMIT,
        BAD_ENDPOINT,
        NETWORK_TIMEOUT,
        UPSTREAM_ERROR,
        LOCAL_ERROR
    }

    public static final class Diagnosis {
        @NonNull public final Kind kind;
        public final int httpStatus;
        @NonNull public final String title;
        @NonNull public final String summary;
        @NonNull public final String actionHint;
        @NonNull public final String redactedRaw;
        public final boolean needsConfigFix;
        public final boolean retryable;

        Diagnosis(@NonNull Kind kind,
                  int httpStatus,
                  @NonNull String title,
                  @NonNull String summary,
                  @NonNull String actionHint,
                  @NonNull String redactedRaw,
                  boolean needsConfigFix,
                  boolean retryable) {
            this.kind = kind;
            this.httpStatus = httpStatus;
            this.title = title;
            this.summary = summary;
            this.actionHint = actionHint;
            this.redactedRaw = redactedRaw;
            this.needsConfigFix = needsConfigFix;
            this.retryable = retryable;
        }

        /** 用于聊天会话内联展示的可读文案（替代裸露 HTTP/JSON）。 */
        @NonNull
        public String inlineBannerText() {
            return title + "：" + summary + "（" + actionHint + "）";
        }
    }

    private static final Pattern HTTP_CODE_RE =
            Pattern.compile("\\bHTTP\\s+(\\d{3})\\b", Pattern.CASE_INSENSITIVE);
    private static final Pattern BEARER_RE =
            Pattern.compile("(?i)(Bearer\\s+)[A-Za-z0-9._~+/=-]{6,}");
    private static final Pattern SK_TOKEN_RE =
            Pattern.compile("\\b(sk-[A-Za-z0-9_-]{3})[A-Za-z0-9_-]{5,}\\b");
    private static final Pattern JSON_SECRET_RE =
            Pattern.compile("(?i)(\"(?:api_?key|token|secret|password|authorization)\"\\s*:\\s*\")([^\"]{4,})(\")");
    private static final Pattern QUERY_KEY_RE =
            Pattern.compile("(?i)([?&](?:key|api_key|appid|token)=)([^&\\s\"']+)");

    private OxModelErrorClassifier() {}

    /** 对原始报错或响应体脱敏，掩码 Bearer Token、sk-* 密钥、URL 查询密钥与 JSON 密钥字段。 */
    @NonNull
    public static String redact(@Nullable String raw) {
        if (raw == null || raw.isEmpty()) return "";
        String s = raw;
        s = BEARER_RE.matcher(s).replaceAll("$1[REDACTED]");
        s = SK_TOKEN_RE.matcher(s).replaceAll("$1***[REDACTED]");
        s = JSON_SECRET_RE.matcher(s).replaceAll("$1[REDACTED]$3");
        s = QUERY_KEY_RE.matcher(s).replaceAll("$1[REDACTED]");
        if (s.length() > 1200) {
            s = s.substring(0, 1200) + "…(truncated)";
        }
        return s.trim();
    }

    @NonNull
    public static Diagnosis classify(@Nullable String rawError) {
        String redacted = redact(rawError);
        String lower = redacted.toLowerCase(Locale.ROOT);

        if (lower.isEmpty()) {
            return new Diagnosis(Kind.LOCAL_ERROR, 0, "请求未完成",
                    "未收到服务端有效响应", "可点击重试或检查模型配置", "", false, true);
        }

        if (lower.contains("echo mode") || lower.contains("no model backend configured")) {
            return new Diagnosis(Kind.UNCONFIGURED, 0, "尚未配置模型接入",
                    "当前 Agent 处于离线回显状态，未配置可用的 Base URL 或 API Key",
                    "点击「修改配置」填写服务商与密钥后再重试", redacted, true, false);
        }

        int code = extractHttpStatus(redacted);

        // 1. 鉴权失败 (401 / 403 / invalid_api_key / authentication fails)
        if (code == 401 || code == 403
                || lower.contains("authentication fail")
                || lower.contains("invalid_api_key")
                || lower.contains("incorrect api key")
                || lower.contains("unauthorized")) {
            return new Diagnosis(Kind.AUTH_FAILED, code, "API 密钥鉴权未通过",
                    "服务端拒绝了当前 API Key（可能未填写、拼写不完整或已失效）",
                    "点击「修改配置」核对 API Key 与服务商地址，修改后可直接重试上一条消息",
                    redacted, true, true);
        }

        // 2. 额度不足或触发限流 (402 / 429)
        if (code == 402 || lower.contains("insufficient_quota") || lower.contains("insufficient balance")) {
            return new Diagnosis(Kind.QUOTA_OR_RATE_LIMIT, code, "账户余额或额度不足",
                    "上游模型服务返回账户额度不足",
                    "请检查服务商账户余额，或切换到其他服务商/模型后重试",
                    redacted, true, true);
        }
        if (code == 429 || lower.contains("rate limit") || lower.contains("too many requests")) {
            return new Diagnosis(Kind.QUOTA_OR_RATE_LIMIT, code, "请求过于频繁（429）",
                    "触发了上游接口的速率或并发限制",
                    "稍等片刻后点击「重试」即可，无需重输消息",
                    redacted, false, true);
        }

        // 3. 模型不存在 vs 端点地址错误 (404 / model_not_found)
        if (lower.contains("model_not_found")
                || lower.contains("model does not exist")
                || lower.contains("unknown model")
                || (code == 404 && lower.contains("model"))) {
            return new Diagnosis(Kind.MODEL_NOT_FOUND, code, "指定的模型不存在",
                    "目标服务端没有找到当前配置的模型 ID",
                    "点击「修改配置」重新拉取并选择该服务商实际支持的模型",
                    redacted, true, true);
        }
        if (code == 404 || lower.contains("malformedurl") || lower.contains("illegal protocol")) {
            return new Diagnosis(Kind.BAD_ENDPOINT, code, "接口地址不正确（404）",
                    "无法在该 Base URL 找到对话补全端点（常见于漏填或多填 /v1）",
                    "点击「修改配置」检查 Base URL 格式后重试",
                    redacted, true, true);
        }

        // 4. 参数或能力不支持 (400 / 422：reasoning_effort / xhigh / context length / tools)
        if (code == 400 || code == 422 || lower.contains("unsupported") || lower.contains("context_length_exceeded")) {
            if (lower.contains("reasoning_effort") || lower.contains("xhigh")) {
                return new Diagnosis(Kind.CAPABILITY_UNSUPPORTED, code, "思考等级不被该模型支持",
                        "目标模型不支持当前请求的思考强度参数（如 xhigh）",
                        "可在配置中将思考等级调回 auto 或 high 后重试",
                        redacted, true, true);
            }
            if (lower.contains("context_length") || lower.contains("maximum context") || lower.contains("too many tokens")) {
                return new Diagnosis(Kind.CAPABILITY_UNSUPPORTED, code, "超出模型上下文长度上限",
                        "本次发送的历史与输入总长度超过了该端点的最大上下文限制",
                        "可调低输入上限或开启历史压缩后点击「重试」",
                        redacted, true, true);
            }
            if (lower.contains("tool") || lower.contains("function")) {
                return new Diagnosis(Kind.CAPABILITY_UNSUPPORTED, code, "工具调用参数不被支持",
                        "当前模型或网关不支持所请求的 tools 参数格式",
                        "可切换支持工具调用的模型后重试",
                        redacted, true, true);
            }
            return new Diagnosis(Kind.CAPABILITY_UNSUPPORTED, code, "请求参数不被服务端接受",
                    "服务端拒绝了部分生成参数（HTTP " + (code > 0 ? code : 400) + "）",
                    "可查看脱敏详情或调整模型高级参数后重试",
                    redacted, true, true);
        }

        // 5. 上游 5xx 错误
        if (code >= 500 && code <= 599) {
            return new Diagnosis(Kind.UPSTREAM_ERROR, code, "模型服务端暂时异常（HTTP " + code + "）",
                    "上游模型网关内部错误或过载",
                    "你的消息已安全保留，稍后点击「重试」即可",
                    redacted, false, true);
        }

        // 6a. 超时：与一般断连分开，用户要能看出是「等太久」还是「连不上」
        if (lower.contains("timeout") || lower.contains("timed out")
                || lower.contains("etimedout")) {
            return new Diagnosis(Kind.NETWORK_TIMEOUT, 0, "请求超时",
                    "服务端在预期时间内没有响应（局域网服务可能未启动，或地址、端口不可达）",
                    "确认服务已运行且地址端口正确后点击「重试」",
                    redacted, false, true);
        }

        // 6b. 明文 HTTP 被系统策略拦截：给出可操作原因，而不是笼统的失败
        if (lower.contains("cleartext")) {
            return new Diagnosis(Kind.BAD_ENDPOINT, 0, "该地址不能使用明文 HTTP",
                    "系统或网络策略拒绝了这次 http:// 请求",
                    "改用 https:// 地址，或确认这是本机/局域网服务后重试",
                    redacted, true, true);
        }

        // 6c. 网络断连 / DNS / TLS / 连接被中途关闭
        if (lower.contains("unknownhost") || lower.contains("unable to resolve host")
                || lower.contains("connectexception") || lower.contains("connection refused")
                || lower.contains("failed to connect")
                || lower.contains("network is unreachable") || lower.contains("ssl")
                || lower.contains("eofexception") || lower.contains("reset")
                || lower.contains("unexpected end of stream") || lower.contains("end of stream")
                || lower.contains("stream was reset") || lower.contains("broken pipe")
                || lower.contains("socketexception") || lower.contains("socket closed")
                || lower.contains("connection closed") || lower.contains("connection abort")) {
            return new Diagnosis(Kind.NETWORK_TIMEOUT, 0, "网络连接失败或超时",
                    "无法连接到模型服务器（请检查网络、局域网服务状态或地址端口）",
                    "恢复网络或确认地址后点击「重试」",
                    redacted, false, true);
        }

        // 兜底：不再把原始技术报文塞进标题/摘要，只保留在脱敏详情里。
        return new Diagnosis(Kind.LOCAL_ERROR, code, "发送未成功",
                "请求未能完成，具体原因见脱敏详情",
                "可点击「重试」；反复失败时查看诊断详情再改配置",
                redacted, false, true);
    }

    private static int extractHttpStatus(@NonNull String s) {
        Matcher m = HTTP_CODE_RE.matcher(s);
        if (m.find()) {
            try {
                return Integer.parseInt(m.group(1));
            } catch (NumberFormatException ignored) { }
        }
        return 0;
    }
}
