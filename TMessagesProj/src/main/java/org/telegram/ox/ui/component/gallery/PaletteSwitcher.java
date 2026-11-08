package org.telegram.ox.ui.component.gallery;

import android.content.Context;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.ui.component.OxChip;
import org.telegram.ox.ui.skin.SkinDocument;
import org.telegram.ox.ui.skin.SkinEngine;

import java.util.ArrayList;
import java.util.List;

/**
 * 调色板切换条：18 套预设横向滚动，点一下换皮肤。
 *
 * <p>G2 验收要求「组件 × 状态 × 18 套调色板的截图」。这个条负责切调色板，
 * 切完整个画廊重绘（{@link SkinEngine} 通知所有监听器）。
 */
public final class PaletteSwitcher {

    /** 18 套预设 id，和 {@code D1-tokens.json} 的 palettes 键一致。 */
    public static final String[] PALETTES = {
            "qingmo-light", "qingmo-dark",
            "nuanzhi-light", "nuanzhi-dark",
            "shuwei-light", "shuwei-dark",
            "yesek-light", "yesek-dark",
            "gongzuotai-light", "gongzuotai-dark",
            "naiyou-light", "naiyou-dark",
            "fangge-light", "fangge-dark",
            "yuedu-light", "yuedu-dark",
            "molan-light", "molan-dark",
    };

    private PaletteSwitcher() {
    }

    /**
     * 构建切换条。
     *
     * @param allSkins 全部 18 套文档，键是预设 id
     * @param onSwitch 切换回调，参数是新文档
     */
    @NonNull
    public static View build(@NonNull Context context,
                             @NonNull JSONObject allSkins,
                             @NonNull Runnable onRebuild) {
        HorizontalScrollView scroll = new HorizontalScrollView(context);
        scroll.setHorizontalScrollBarEnabled(false);

        LinearLayout row = new LinearLayout(context);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setPadding(dp(context, 16), dp(context, 8), dp(context, 16), dp(context, 8));
        scroll.addView(row);

        String current = currentId();

        for (String pid : PALETTES) {
            JSONObject docJson = allSkins.optJSONObject(pid);
            if (docJson == null) continue;

            OxChip chip = new OxChip(context);
            chip.setText(shortName(pid));
            chip.setSelectedState(pid.equals(current));
            chip.view().setOnClickListener(v -> {
                SkinDocument doc = SkinDocument.fromJson(docJson);
                SkinEngine.setDocument(doc, doc.tokens, doc.isDark());
                onRebuild.run();
            });
            org.telegram.ox.ui.motion.OxMotion.press(chip.view());

            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            lp.rightMargin = dp(context, 6);
            row.addView(chip.view(), lp);
        }

        return scroll;
    }

    @Nullable
    private static String currentId() {
        SkinDocument d = SkinEngine.document();
        return d == null ? null : d.id();
    }

    /** {@code qingmo-light} → {@code 青墨 浅}。 */
    @NonNull
    private static String shortName(@NonNull String id) {
        int dash = id.lastIndexOf('-');
        String base = dash > 0 ? id.substring(0, dash) : id;
        String mode = dash > 0 ? id.substring(dash + 1) : "";
        String zh = ZH.get(base);
        if (zh == null) zh = base;
        return zh + ("dark".equals(mode) ? " 深" : " 浅");
    }

    private static final java.util.Map<String, String> ZH = new java.util.HashMap<>();

    static {
        ZH.put("qingmo", "青墨");
        ZH.put("nuanzhi", "暖纸");
        ZH.put("shuwei", "鼠尾草");
        ZH.put("yesek", "夜色");
        ZH.put("gongzuotai", "工作台");
        ZH.put("naiyou", "奶油");
        ZH.put("fangge", "方格纸");
        ZH.put("yuedu", "阅读");
        ZH.put("molan", "墨蓝");
    }

    private static int dp(@NonNull Context context, float value) {
        return Math.round(android.util.TypedValue.applyDimension(
                android.util.TypedValue.COMPLEX_UNIT_DIP, value,
                context.getResources().getDisplayMetrics()));
    }
}
