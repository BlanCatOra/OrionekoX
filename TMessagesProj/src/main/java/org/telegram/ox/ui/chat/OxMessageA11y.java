package org.telegram.ox.ui.chat;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * F-11：消息气泡的 TalkBack 语义。
 *
 * <p>原来气泡只有子 View 的零散 contentDescription，TalkBack 会把整块 DOM
 * 念一遍，听不出「谁说的、什么类型」。现在统一生成一句：
 *
 * <ul>
 *   <li>用户消息：{@code 我说：<内容>，<时间>}</li>
 *   <li>助手消息：{@code <助手名> 回复：<内容>，<时间>}</li>
 *   <li>工具卡片：{@code <工具名>，<状态>，<结果摘要>}</li>
 *   <li>图片：{@code <发送者> 发了一张图片，<时间>}</li>
 *   <li>文件：{@code <发送者> 发了一个文件 <文件名>，<时间>}</li>
 * </ul>
 *
 * <p>纯函数，不依赖 Android 框架，便于单测。
 */
public final class OxMessageA11y {

    private OxMessageA11y() {}

    /** 内容摘要上限，超过截断。 */
    public static final int SUMMARY_MAX = 60;

    /**
     * 生成一条消息的无障碍描述。
     *
     * @param isOut      是否用户发出
     * @param sender     发送者名字（用户消息传「我」也行，内部会覆盖）
     * @param kind       消息类型名，见 {@link Kind}
     * @param text       正文
     * @param fileName   文件名（kind=FILE 时用）
     * @param timeLabel  时间标签，如「14:23」
     */
    @NonNull
    public static String describe(boolean isOut,
                                  @Nullable String sender,
                                  @NonNull Kind kind,
                                  @Nullable String text,
                                  @Nullable String fileName,
                                  @Nullable String timeLabel) {
        String who = isOut ? "我" : (sender == null || sender.trim().isEmpty() ? "Agent" : sender.trim());
        String time = timeLabel == null || timeLabel.trim().isEmpty() ? "" : "，" + timeLabel.trim();
        String body = summarize(text);

        switch (kind) {
            case TOOL:
                // 工具卡片：<工具名>，<状态>，<结果摘要>
                return who + " 调用了工具，" + body + time;
            case WORKING:
                return who + " 正在处理，" + body + time;
            case IMAGE:
                return who + " 发了一张图片" + time;
            case FILE: {
                String name = fileName == null || fileName.trim().isEmpty() ? "文件" : fileName.trim();
                return who + " 发了一个文件 " + name + time;
            }
            case SYSTEM:
                return "系统消息，" + body + time;
            case TEXT:
            default:
                return isOut ? ("我说：" + body + time) : (who + " 回复：" + body + time);
        }
    }

    /** 消息类型，和 {@code ChatMessage.Kind} 一一对应。 */
    public enum Kind { TEXT, IMAGE, FILE, TOOL, WORKING, SYSTEM }

    /** 把 {@code ChatMessage.Kind} 转成本类的 Kind。 */
    @NonNull
    public static Kind fromChatKind(@Nullable String name) {
        if (name == null) return Kind.TEXT;
        switch (name) {
            case "IMAGE":
                return Kind.IMAGE;
            case "FILE":
                return Kind.FILE;
            case "TOOL":
                return Kind.TOOL;
            case "WORKING":
                return Kind.WORKING;
            case "SYSTEM":
                return Kind.SYSTEM;
            default:
                return Kind.TEXT;
        }
    }

    /** 内容摘要：去掉换行、压空格、截断。 */
    @NonNull
    public static String summarize(@Nullable String text) {
        if (text == null) return "";
        String flat = text.replace('\n', ' ').replace('\r', ' ').trim();
        // 压掉连续空格。
        StringBuilder sb = new StringBuilder(flat.length());
        boolean prevSpace = false;
        for (int i = 0; i < flat.length(); i++) {
            char c = flat.charAt(i);
            boolean space = c == ' ';
            if (space && prevSpace) continue;
            sb.append(c);
            prevSpace = space;
        }
        String out = sb.toString();
        if (out.length() <= SUMMARY_MAX) return out;
        return out.substring(0, SUMMARY_MAX) + "…";
    }
}
