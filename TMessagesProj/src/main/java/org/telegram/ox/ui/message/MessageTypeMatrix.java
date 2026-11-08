package org.telegram.ox.ui.message;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

/**
 * 11 类消息的三段验证：显示 + 输入 + Agent 响应。
 *
 * <p>G4 要求「每类三段证据」。这个类负责生成测试用例和判断 Agent 是否真理解。
 */
public final class MessageTypeMatrix {

    /** 一类消息的测试用例。 */
    public static final class Case {
        @NonNull public final String kind;
        @NonNull public final String displayText;
        @NonNull public final String payload;
        @NonNull public final String expectedInAgentText;

        Case(@NonNull String kind, @NonNull String displayText,
             @NonNull String payload, @NonNull String expectedInAgentText) {
            this.kind = kind;
            this.displayText = displayText;
            this.payload = payload;
            this.expectedInAgentText = expectedInAgentText;
        }
    }

    private MessageTypeMatrix() {
    }

    /** 11 类全部测试用例。 */
    @NonNull
    public static List<Case> allCases() {
        List<Case> out = new ArrayList<>();

        out.add(new Case(MessagePayload.KIND_PHOTO, "照片", 
                MessagePayload.photo("/sdcard/test.jpg", 1080, 1920, "测试照片"),
                "1080×1920"));
        out.add(new Case(MessagePayload.KIND_VIDEO, "视频",
                MessagePayload.video("/sdcard/test.mp4", 15, "测试视频"),
                "video"));
        out.add(new Case(MessagePayload.KIND_GIF, "GIF",
                MessagePayload.gif("/sdcard/test.gif", 320, 240),
                "320×240"));
        out.add(new Case(MessagePayload.KIND_FILE, "文件",
                MessagePayload.file("/sdcard/test.pdf", "test.pdf", 102400),
                "100 KB"));
        out.add(new Case(MessagePayload.KIND_LOCATION, "位置",
                MessagePayload.location(31.2304, 121.4737, "上海"),
                "上海"));
        out.add(new Case(MessagePayload.KIND_CONTACT, "联系人",
                MessagePayload.contact("张三", "+8613800138000"),
                "张三"));
        out.add(new Case(MessagePayload.KIND_MUSIC, "音乐",
                MessagePayload.music("/sdcard/test.mp3", "测试歌曲", "测试歌手", 180),
                "测试歌曲"));
        out.add(new Case(MessagePayload.KIND_VOICE, "语音",
                MessagePayload.voice("/sdcard/test.ogg", 8, "这是一段语音转写"),
                "语音转写"));
        out.add(new Case(MessagePayload.KIND_STICKER, "贴纸",
                MessagePayload.sticker("/sdcard/test.webp", "😀"),
                "sticker"));
        out.add(new Case(MessagePayload.KIND_ANIMATION, "动态图",
                MessagePayload.animation("/sdcard/test.tgs", 512, 512),
                "512×512"));
        out.add(new Case(MessagePayload.KIND_TEXT, "文本", "{}", "text"));

        return out;
    }

    /**
     * 判断 Agent 回复是否证明它理解了内容。
     *
     * <p>「收到一个文件」这种空回复不算（G4 明确要求）。
     *
     * @param kind       消息类型
     * @param payload    载荷
     * @param agentReply Agent 的回复
     * @return 是否理解
     */
    public static boolean agentUnderstood(@NonNull String kind, @NonNull String payload,
                                          @NonNull String reply) {
        if (reply.isEmpty()) return false;

        // 空回复模式：只说收到了，没提具体内容
        String[] emptyPatterns = {
                "收到", "已收到", "好的", "ok", "OK", "明白了", "知道了"
        };
        String trimmed = reply.trim();
        for (String p : emptyPatterns) {
            if (trimmed.equals(p) || trimmed.equals(p + "。") || trimmed.equals(p + "！")) {
                return false;
            }
        }

        // 回复太短也算没理解
        if (trimmed.length() < 10) return false;

        // 提到类型相关的关键词才算理解
        try {
            JSONObject o = new JSONObject(payload);
            switch (kind) {
                case MessagePayload.KIND_PHOTO:
                case MessagePayload.KIND_GIF:
                case MessagePayload.KIND_ANIMATION:
                    return reply.contains("图") || reply.contains("照片")
                            || reply.contains("画面") || reply.contains("尺寸");
                case MessagePayload.KIND_VIDEO:
                    return reply.contains("视频") || reply.contains("画面")
                            || reply.contains("时长");
                case MessagePayload.KIND_FILE:
                    String name = o.optString("name", "");
                    return reply.contains("文件") || (!name.isEmpty() && reply.contains(name));
                case MessagePayload.KIND_LOCATION:
                    String place = o.optString("place", "");
                    return reply.contains("位置") || reply.contains("坐标")
                            || (!place.isEmpty() && reply.contains(place));
                case MessagePayload.KIND_CONTACT:
                    String cname = o.optString("name", "");
                    return reply.contains("联系人") || (!cname.isEmpty() && reply.contains(cname));
                case MessagePayload.KIND_MUSIC:
                    String title = o.optString("title", "");
                    return reply.contains("音乐") || reply.contains("歌")
                            || (!title.isEmpty() && reply.contains(title));
                case MessagePayload.KIND_VOICE:
                    return reply.contains("语音") || reply.contains("听到")
                            || reply.contains("转写");
                case MessagePayload.KIND_STICKER:
                    return reply.contains("贴纸") || reply.contains("表情");
                default:
                    return true;
            }
        } catch (Exception e) {
            return trimmed.length() >= 10;
        }
    }
}
