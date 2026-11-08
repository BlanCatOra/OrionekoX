package org.telegram.ox.ui.home;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * 一张卡片的数据。
 *
 * <p>同一份数据在四种尺寸下排布不同：
 * <ul>
 *   <li>1×1：标签 + 正文（2 行）+ 脚注</li>
 *   <li>2×1：横向，标签浮左上，大数字或正文在右，正文 1 行</li>
 *   <li>1×2：竖长，正文 7 行</li>
 *   <li>2×2：放大数字（56sp）和正文（15sp，8 行）</li>
 * </ul>
 *
 * <p>内容为空的字段在对应尺寸下不显示，不留空行。
 */
public final class OxCardData {

    /** 卡片 id，跳转和存本地都用它。 */
    @NonNull public final String id;
    /** 标签。 */
    @NonNull public final String label;
    /** 正文。可空。 */
    @Nullable public final String body;
    /** 大数字。可空。有它时优先于正文。 */
    @Nullable public final String big;
    /** 脚注。可空。 */
    @Nullable public final String foot;
    /** 底色样式：cardSurface / cardAccent / cardWarm。 */
    @NonNull public final String style;
    /** 标签用强调色。 */
    public final boolean accentLabel;
    /** 当前尺寸。 */
    @NonNull public OxCardSize size;
    /** 是否被隐藏。 */
    public boolean hidden;

    public OxCardData(@NonNull String id, @NonNull String label,
                      @Nullable String body, @Nullable String big, @Nullable String foot,
                      @NonNull String style, boolean accentLabel, @NonNull OxCardSize size) {
        this.id = id;
        this.label = label;
        this.body = body;
        this.big = big;
        this.foot = foot;
        this.style = style;
        this.accentLabel = accentLabel;
        this.size = size;
    }

    /** A widget instance keeps its own identity; content/navigation use its template kind. */
    public String kind() { int at=id.indexOf('@'); return at<0?id:id.substring(0,at); }
    public OxCardData copy(String instanceId) {
        OxCardData copy=new OxCardData(instanceId,label,body,big,foot,style,accentLabel,size);
        copy.hidden=hidden;return copy;
    }

    /** 有正文或大数字。两者都没有时卡片只显示标签。 */
    public boolean hasContent() {
        return big != null || body != null;
    }

    /**
     * 这个尺寸下正文显示几行。
     *
     * <p>1×1 两行，2×1 一行，1×2 七行，2×2 八行。
     */
    public int bodyLines() {
        switch (size) {
            case S2x1: return 1;
            case S1x2: return 7;
            case S2x2: return 8;
            default:   return 2;
        }
    }

    /** 这个尺寸下大数字的字号。 */
    public float bigSp() {
        switch (size) {
            case S2x1: return 44f;
            case S2x2: return 56f;
            case S1x2: return 40f;
            default:   return 26f;
        }
    }

    /** 这个尺寸下正文的字号。 */
    public float bodySp() {
        switch (size) {
            case S2x2: return 15f;
            case S1x2: return 14f;
            default:   return 13f;
        }
    }

    /** 这个尺寸下标签的字号。 */
    public float labelSp() {
        return size == OxCardSize.S2x2 ? 12f : 11f;
    }

    /** 这个尺寸下脚注的字号。 */
    public float footSp() {
        return size == OxCardSize.S2x2 ? 11f : 10f;
    }

    /** 是否横向排布（2×1）。 */
    public boolean isHorizontal() {
        return size == OxCardSize.S2x1;
    }
}
