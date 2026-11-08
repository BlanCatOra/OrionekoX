package org.telegram.ox.ui.message;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

/**
 * 11 类消息的结构化载荷。
 *
 * <p>每类一个构造器，产出 {@code OxChatEntry.payload} 的 JSON 字符串。
 * 送给 Agent 时按 provider 能力判断：多模态送原始内容，非多模态送结构化描述。
 */
public final class MessagePayload {

    /** 消息类型常量。 */
    public static final String KIND_TEXT = "text";
    public static final String KIND_PHOTO = "photo";
    public static final String KIND_VIDEO = "video";
    public static final String KIND_GIF = "gif";
    public static final String KIND_FILE = "file";
    public static final String KIND_LOCATION = "location";
    public static final String KIND_CONTACT = "contact";
    public static final String KIND_MUSIC = "music";
    public static final String KIND_VOICE = "voice";
    public static final String KIND_STICKER = "sticker";
    public static final String KIND_ANIMATION = "animation";

    private MessagePayload() {
    }

    // ---------- 各类载荷 ----------

    @NonNull
    public static String photo(@NonNull String path, int width, int height,
                              @Nullable String caption) {
        return build(KIND_PHOTO, o -> {
            o.put("path", path);
            o.put("width", width);
            o.put("height", height);
            if (caption != null) o.put("caption", caption);
        });
    }

    @NonNull
    public static String video(@NonNull String path, int durationSec,
                              @Nullable String caption) {
        return build(KIND_VIDEO, o -> {
            o.put("path", path);
            o.put("duration", durationSec);
            if (caption != null) o.put("caption", caption);
        });
    }

    @NonNull
    public static String gif(@NonNull String path, int width, int height) {
        return build(KIND_GIF, o -> {
            o.put("path", path);
            o.put("width", width);
            o.put("height", height);
        });
    }

    @NonNull
    public static String file(@NonNull String path, @NonNull String name, long size) {
        return build(KIND_FILE, o -> {
            o.put("path", path);
            o.put("name", name);
            o.put("size", size);
        });
    }

    @NonNull
    public static String location(double lat, double lon, @Nullable String placeName) {
        return build(KIND_LOCATION, o -> {
            o.put("lat", lat);
            o.put("lon", lon);
            if (placeName != null) o.put("place", placeName);
        });
    }

    @NonNull
    public static String contact(@NonNull String name, @NonNull String phone) {
        return build(KIND_CONTACT, o -> {
            o.put("name", name);
            o.put("phone", phone);
        });
    }

    @NonNull
    public static String music(@NonNull String path, @NonNull String title,
                              @NonNull String artist, int durationSec) {
        return build(KIND_MUSIC, o -> {
            o.put("path", path);
            o.put("title", title);
            o.put("artist", artist);
            o.put("duration", durationSec);
        });
    }

    @NonNull
    public static String voice(@NonNull String path, int durationSec,
                              @Nullable String transcript) {
        return build(KIND_VOICE, o -> {
            o.put("path", path);
            o.put("duration", durationSec);
            if (transcript != null) o.put("transcript", transcript);
        });
    }

    @NonNull
    public static String sticker(@NonNull String path, @NonNull String emoji) {
        return build(KIND_STICKER, o -> {
            o.put("path", path);
            o.put("emoji", emoji);
        });
    }

    @NonNull
    public static String animation(@NonNull String path, int width, int height) {
        return build(KIND_ANIMATION, o -> {
            o.put("path", path);
            o.put("width", width);
            o.put("height", height);
        });
    }

    // ---------- 送给 Agent 的文本 ----------

    /**
     * 把载荷转成给 Agent 看的文本。
     *
     * @param kind       消息类型
     * @param payload    载荷 JSON
     * @param multimodal provider 是否支持多模态
     * @return 送给模型的文本；多模态时返回原始内容标记，非多模态时返回结构化描述
     */
    @NonNull
    public static String toAgentText(@NonNull String kind, @Nullable String payload,
                                     boolean multimodal) {
        if (payload == null || payload.isEmpty()) return "[" + kind + "]";

        JSONObject o;
        try {
            o = new JSONObject(payload);
        } catch (Exception e) {
            return "[" + kind + "]";
        }

        switch (kind) {
            case KIND_PHOTO:
            case KIND_VIDEO:
            case KIND_GIF:
            case KIND_ANIMATION:
            case KIND_STICKER:
                if (multimodal) {
                    // 多模态：送原始文件路径，由 provider 读
                    return "[image:" + o.optString("path", "") + "]";
                }
                return describeMedia(kind, o);

            case KIND_VOICE:
                if (multimodal) {
                    return "[audio:" + o.optString("path", "") + "]";
                }
                String transcript = o.optString("transcript", "");
                return transcript.isEmpty()
                        ? "[语音 " + o.optInt("duration", 0) + " 秒，无转写]"
                        : "[语音转写] " + transcript;

            case KIND_FILE:
                return "[文件] " + o.optString("name", "")
                        + " (" + formatSize(o.optLong("size", 0)) + ")";

            case KIND_LOCATION:
                String place = o.optString("place", "");
                return "[位置] " + (place.isEmpty() ? "" : place + " ")
                        + "(" + o.optDouble("lat", 0) + ", " + o.optDouble("lon", 0) + ")";

            case KIND_CONTACT:
                return "[联系人] " + o.optString("name", "")
                        + " " + o.optString("phone", "");

            case KIND_MUSIC:
                return "[音乐] " + o.optString("title", "")
                        + " - " + o.optString("artist", "")
                        + " (" + o.optInt("duration", 0) + " 秒)";

            default:
                return "[" + kind + "]";
        }
    }

    @NonNull
    private static String describeMedia(@NonNull String kind, @NonNull JSONObject o) {
        int w = o.optInt("width", 0);
        int h = o.optInt("height", 0);
        String caption = o.optString("caption", "");
        StringBuilder sb = new StringBuilder("[").append(kind);
        if (w > 0 && h > 0) sb.append(" ").append(w).append("×").append(h);
        sb.append("]");
        if (!caption.isEmpty()) sb.append(" ").append(caption);
        return sb.toString();
    }

    @NonNull
    private static String formatSize(long bytes) {
        if (bytes < 1024) return bytes + " B";
        if (bytes < 1024 * 1024) return (bytes / 1024) + " KB";
        return String.format("%.1f MB", bytes / 1024.0 / 1024.0);
    }

    // ---------- 工具 ----------

    private interface Filler {
        void fill(JSONObject o) throws Exception;
    }

    @NonNull
    private static String build(@NonNull String kind, @NonNull Filler f) {
        JSONObject o = new JSONObject();
        try {
            o.put("kind", kind);
            f.fill(o);
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("MessagePayload", "解析 JSON 失败", t);
        }
        return o.toString();
    }
}
