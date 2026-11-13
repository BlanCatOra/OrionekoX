package org.telegram.ox;

import android.widget.TextView;

import androidx.annotation.NonNull;

/**
 * 正文排版令牌：行距倍数与段距。
 *
 * <p>行距倍数统一在这里定义，界面按用途取用，不再各页写死 1.2 / 1.25 / 1.3 / 1.35。
 *
 * <ul>
 *   <li>{@link #BODY}：消息正文、工具展开正文，1.5 倍；</li>
 *   <li>{@link #CODE}：等宽代码块，1.5 倍；</li>
 *   <li>{@link #LABEL}：卡片标题与短标签，1.25 倍；</li>
 *   <li>{@link #META}：时间戳、状态、辅助说明，1.2 倍；</li>
 *   <li>{@link #DIALOG}：弹层与提示正文，1.35 倍。</li>
 * </ul>
 *
 * <p>调用 {@link #apply(TextView, float)} 设置的是倍数（extra=0），换设备与字号后行高按字体度量等比变化。
 */
public final class OxTextMetrics {

    private OxTextMetrics() { }

    /** 消息正文行距倍数。 */
    public static final float BODY = 1.5f;
    /** 代码块行距倍数（代码块是等宽短行，比正文紧一点）。 */
    public static final float CODE = 1.35f;
    /** 卡片标题与短标签。 */
    public static final float LABEL = 1.25f;
    /** 时间戳、状态与辅助说明。 */
    public static final float META = 1.2f;
    /** 弹层与提示正文。 */
    public static final float DIALOG = 1.35f;

    /** 段间空行（消息内部分段）保留的最大连续空行数。 */
    public static final int MAX_BLANK_LINES = 1;

    /** 给 TextView 设行距倍数。 */
    public static void apply(@NonNull TextView view, float lineMult) {
        view.setLineSpacing(0, lineMult);
    }

    /**
     * 合并连续的空白行：多段空行合并为一段。
     *
     * <p>模型输出偶尔会出现两三行连续空白，渲染成一大截空白，看起来像排版错误。
     * 段间保留一行空行即达到分段意图。
     */
    @NonNull
    public static String collapseBlankLines(@NonNull String text) {
        if (text.isEmpty()) return text;
        StringBuilder sb = new StringBuilder(text.length());
        int newlineRun = 0;
        for (int i = 0; i < text.length(); i++) {
            char c = text.charAt(i);
            if (c == '\n') {
                newlineRun++;
                int keep = MAX_BLANK_LINES + 1;
                if (newlineRun <= keep) sb.append(c);
            } else {
                newlineRun = 0;
                sb.append(c);
            }
        }
        return sb.toString();
    }
}
