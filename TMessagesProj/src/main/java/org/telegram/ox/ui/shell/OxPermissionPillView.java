package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 权限摘要胶囊（LB41）。
 *
 * <p>收起时一行显示「ADB 已授权 · Shizuku 未连接」这类摘要；展开时列出
 * 每一项的真实状态。状态由调用方回读真实授权结果传入，本类不猜。
 *
 * <p>ADB 与 Shizuku 并列显示，不分主次——两条路都能用，用户自己选。
 */
public final class OxPermissionPillView extends View {

    /** 一项权限。 */
    public static final class Entry {
        @NonNull public final String name;
        public final boolean granted;

        public Entry(@NonNull String name, boolean granted) {
            this.name = name;
            this.granted = granted;
        }
    }

    private static final float PILL_H_DP = 30f;
    private static final float PAD_DP = 14f;

    private final Paint bg = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint text = new Paint(Paint.ANTI_ALIAS_FLAG);
    private Entry[] entries = new Entry[0];
    private boolean expanded;
    private float pad, pillH;
    /**
     * 顶部偏移。
     *
     * <p>层是全屏 MATCH_PARENT，onDraw 从 y=0 开始画——胶囊会贴在屏幕
     * 最顶，压住标题「设置」和搜索框。这个偏移把它推到标题下方。
     */
    private float topOffset;

    public OxPermissionPillView(@NonNull Context context) {
        super(context);
        float d = getResources().getDisplayMetrics().density;
        pad = PAD_DP * d;
        pillH = PILL_H_DP * d;
        bg.setColor(0xCC2A2E2B);
        text.setColor(0xFFF2F0E8);
        text.setTextSize(11.5f * getResources().getDisplayMetrics().scaledDensity);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    /** 设置真实授权状态。 */
    public void setEntries(@NonNull Entry[] next) {
        entries = next.clone();
        requestLayout();
        invalidate();
    }

    /** 设置顶部偏移（px）。宿主按标题栏高度算。 */
    public void setTopOffset(float px) {
        topOffset = Math.max(0f, px);
        invalidate();
    }

    /** 展开/收起。 */
    /** 是否展开（LB29 点击切换用）。 */
    public boolean isExpanded() {
        return expanded;
    }

    public void setExpanded(boolean on) {
        expanded = on;
        requestLayout();
        invalidate();
    }

    /** 无障碍：把每项状态读出来。 */
    @Override
    public CharSequence getContentDescription() {
        if (entries.length == 0) return null;
        StringBuilder sb = new StringBuilder("权限：");
        for (int i = 0; i < entries.length; i++) {
            if (i > 0) sb.append("，");
            sb.append(entries[i].name).append(entries[i].granted ? "已授权" : "未授权");
        }
        return sb.toString();
    }

    @Override
    protected void onMeasure(int wSpec, int hSpec) {
        int w = MeasureSpec.getSize(wSpec);
        int lines = expanded ? Math.max(1, entries.length) : 1;
        int h = Math.round(pillH * lines + (expanded ? pad * 0.6f * (lines - 1) : 0));
        setMeasuredDimension(w, h);
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        // 用 enabled() 不用 shouldDraw()：后者看 isShown()，而胶囊在
        // setPermissionEntries 时刚 addView，isShown() 还是 false——
        // 状态喂进去了但一帧都不画（实测 pill=true n=2 但屏幕上看不到）。
        if (!OxEffect.enabled("permission_pill")) return;

        int w = getWidth();
        if (!expanded) {
            // 收起：一行摘要。
            canvas.drawRoundRect(0, topOffset, w, topOffset + pillH, pillH / 2f, pillH / 2f, bg);
            canvas.drawText(summary(), pad,
                    topOffset + pillH / 2f + text.getTextSize() * 0.35f, text);
            return;
        }
        // 展开：每项一行。
        float y = topOffset;
        for (Entry e : entries) {
            canvas.drawRoundRect(0, y, w, y + pillH * 0.9f, pillH * 0.45f, pillH * 0.45f, bg);
            canvas.drawText(e.name + (e.granted ? " · 已授权" : " · 未授权"),
                    pad, y + pillH * 0.45f + text.getTextSize() * 0.35f, text);
            y += pillH + pad * 0.6f;
        }
    }

    /** 收起时的摘要文字。 */
    @NonNull
    private String summary() {
        if (entries.length == 0) return "无权限项";
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < entries.length; i++) {
            if (i > 0) sb.append(" · ");
            sb.append(entries[i].name).append(entries[i].granted ? " 已授权" : " 未连接");
        }
        return sb.toString();
    }
}
