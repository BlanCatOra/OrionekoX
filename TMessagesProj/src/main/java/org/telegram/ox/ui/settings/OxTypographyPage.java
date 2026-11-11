package org.telegram.ox.ui.settings;

import android.os.Bundle;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxMode;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.shell.OxInsets;
import org.telegram.ox.ui.shell.OxMaterialActivity;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * 排版设置：字体、字号、字重。
 *
 * <p>Q03 要求「App 内字体、字号、字重有预览与调整，支持范围按字体能力呈现，
 * 不跳到系统字体页代替」。
 *
 * <p>原来设置里只有一行「字体与字号 / 跟随系统」，点它跳到系统显示设置——
 * 那是把用户推给系统，不是 App 内可调。这个页面把三件事都放在 App 内，
 * 并且每一项都带实时预览：改之前能看到效果，不用改完再退出去看。
 *
 * <p>「支持范围按字体能力呈现」的意思是：只列项目里真有字形的字体，
 * 不列一个选了会掉字形的选项。
 */
public class OxTypographyPage extends OxMaterialActivity {

    /** 正文字号档位。 */
    private static final float[] SCALES = {0.85f, 1f, 1.15f, 1.3f};
    /** 档位显示名。 */
    private static final String[] SCALE_NAMES = {"小", "标准", "大", "特大"};

    /** 字体族 id。 */
    private static final String[] FONT_IDS = {"regular", "medium", "serif", "mono"};
    /** 字体族显示名。 */
    private static final String[] FONT_NAMES = {"常规", "中等", "衬线", "等宽"};

    private LinearLayout content;

    @Override
    protected void onCreate(@Nullable Bundle b) {
        super.onCreate(b);
        org.telegram.ox.ui.settings.OxSettingsActivity.loadSkinIfNeeded(this);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.addView(buildHeader(), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(56)));

        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(0, dp(12), 0, dp(40));
        scroll.addView(content, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        root.addView(scroll, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        setContentView(root);
        OxInsets.edgeToEdge(this);
        OxInsets.applyTop(root);
        OxMotion.fadeSlideInX(root, OxMotion.PAGE_ENTER_DX);
        OxMotion.applyPageTransition(this);

        rebuild();
    }

    @NonNull
    private View buildHeader() {
        LinearLayout header = new LinearLayout(this);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(16), 0, dp(16), 0);

        TextView back = new TextView(this);
        back.setText("\u2039");
        back.setTextSize(TypedValue.COMPLEX_UNIT_SP, 26f);
        back.setIncludeFontPadding(false);
        back.setTextColor(color("foreground", 0xFF0A251F));
        back.setGravity(Gravity.CENTER);
        back.setClickable(true);
        back.setFocusable(true);
        back.setContentDescription("返回");
        back.setOnClickListener(v -> finish());
        OxMotion.press(back);
        header.addView(back, new LinearLayout.LayoutParams(dp(44), dp(44)));

        TextView title = new TextView(this);
        title.setText("排版");
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f);
        title.setTypeface(OxFonts.medium(this));
        title.setIncludeFontPadding(false);
        title.setTextColor(color("foreground", 0xFF0A251F));
        title.setGravity(Gravity.CENTER);
        header.addView(title, new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        View spacer = new View(this);
        header.addView(spacer, new LinearLayout.LayoutParams(dp(44), dp(44)));
        return header;
    }

    private void rebuild() {
        content.removeAllViews();

        // 预览放最上面：改任何一项都能立刻看到结果。
        content.addView(sectionTitle("预览"));
        content.addView(buildPreview(), cardLp());
        content.addView(gap(org.telegram.ox.ui.shell.OxSpace.LOOSE));

        content.addView(sectionTitle("字体"));
        LinearLayout fontCard = card();
        fontCard.addView(row("字体族", fontName(), this::pickFont));
        fontCard.addView(divider());
        fontCard.addView(row("字号", scaleName(), this::pickScale));
        fontCard.addView(divider());
        fontCard.addView(row("字重", "跟随字体族", () -> {
            // 字重由字体族决定：regular 是常规，medium 是中等。
            // 单独再给一个字重滑块会跟字体族打架，所以这里如实说明。
            OxDialog.alert(this, "字重",
                    "字重由字体族决定：「常规」用常规字重，「中等」用中等字重。\n\n"
                            + "要更粗的正文，选「中等」字体族。");
        }));
        content.addView(fontCard, cardLp());

        // 2026-11-12（UI-14）：输入框材质。
        //
        // 之前输入框材质只能跟着全局 material_study 走，用户没法单独调。
        // 现在四档：跟随皮肤 / 玻璃 / 实色 / 描边。
        content.addView(gap(org.telegram.ox.ui.shell.OxSpace.LOOSE));
        content.addView(sectionTitle("\u8f93\u5165\u6846"));
        LinearLayout composerCard = card();
        composerCard.addView(row("\u6750\u8d28",
                OxMode.composerMaterialName(), this::pickComposerMaterial));
        content.addView(composerCard, cardLp());

        // 2026-11-12（UI-14）：消息形态。
        content.addView(gap(org.telegram.ox.ui.shell.OxSpace.LOOSE));
        content.addView(sectionTitle("\u6d88\u606f"));
        LinearLayout msgCard = card();
        msgCard.addView(row("\u5f62\u6001",
                OxMode.bubbleFormName(), this::pickBubbleForm));
        content.addView(msgCard, cardLp());

        content.addView(gap(org.telegram.ox.ui.shell.OxSpace.LOOSE));
        content.addView(sectionTitle("说明"));
        LinearLayout note = card();
        note.addView(infoRow("作用范围", "聊天正文与列表文字"));
        note.addView(divider());
        note.addView(infoRow("不跟随系统", "App 内独立设置"));
        content.addView(note, cardLp());
    }

    /** 预览块：用当前设置渲染一段真实文字。 */
    @NonNull
    private View buildPreview() {
        LinearLayout box = card();
        box.setPadding(dp(16), dp(16), dp(16), dp(16));

        TextView t = new TextView(this);
        t.setText("今天的风从东边来，带着一点潮湿。");
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f * OxMode.getBodyScale());
        t.setTypeface(bodyTypeface());
        t.setIncludeFontPadding(false);
        t.setLineSpacing(0, 1.5f);
        t.setTextColor(color("foreground", 0xFF0A251F));
        box.addView(t, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        TextView sub = new TextView(this);
        sub.setText("The quick brown fox jumps over the lazy dog. 0123456789");
        sub.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f * OxMode.getBodyScale());
        sub.setTypeface(bodyTypeface());
        sub.setIncludeFontPadding(false);
        sub.setLineSpacing(0, 1.5f);
        sub.setTextColor(color("muted", 0xFF666D60));
        LinearLayout.LayoutParams subLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        subLp.topMargin = dp(8);
        box.addView(sub, subLp);

        return box;
    }

    /** 当前字体族对应的 Typeface。 */
    @NonNull
    private android.graphics.Typeface bodyTypeface() {
        switch (OxMode.getBodyFont()) {
            case "medium":
                return OxFonts.medium(this);
            case "serif":
                return OxFonts.serif(this);
            case "mono":
                return OxFonts.mono();
            case "regular":
            default:
                return OxFonts.regular(this);
        }
    }

    /** 字体族显示名。 */
    @NonNull
    private String fontName() {
        String id = OxMode.getBodyFont();
        for (int i = 0; i < FONT_IDS.length; i++) {
            if (FONT_IDS[i].equals(id)) return FONT_NAMES[i];
        }
        return FONT_NAMES[0];
    }

    /** 字号显示名。 */
    @NonNull
    private String scaleName() {
        float s = OxMode.getBodyScale();
        for (int i = 0; i < SCALES.length; i++) {
            if (Math.abs(SCALES[i] - s) < 0.01f) return SCALE_NAMES[i];
        }
        return SCALE_NAMES[1];
    }

    /** 选字体族。 */
    private void pickFont() {
        String cur = OxMode.getBodyFont();
        OxDialog.Item[] items = new OxDialog.Item[FONT_IDS.length];
        for (int i = 0; i < FONT_IDS.length; i++) {
            items[i] = new OxDialog.Item(FONT_NAMES[i], false, FONT_IDS[i].equals(cur));
        }
        OxDialog.sheet(this, "字体族", items, which -> {
            if (which < 0 || which >= FONT_IDS.length) return;
            OxMode.setBodyFont(FONT_IDS[which]);
            rebuild();
        });
    }

    /** 选字号。 */
    /** 输入框材质四选一（2026-11-12，UI-14）。 */
    /** 消息形态二选一（2026-11-12，UI-14）。 */
    private void pickBubbleForm() {
        String[] names = {"\u7ad6\u7ebf", "\u6c14\u6ce1"};
        int cur = OxMode.getBubbleForm();
        OxDialog.Item[] items = new OxDialog.Item[names.length];
        for (int i = 0; i < names.length; i++) {
            items[i] = new OxDialog.Item(names[i], false, i == cur);
        }
        OxDialog.sheet(this, "\u6d88\u606f\u5f62\u6001", items, which -> {
            if (which < 0 || which >= names.length) return;
            OxMode.setBubbleForm(which);
            rebuild();
        });
    }

    private void pickComposerMaterial() {
        String[] names = {"\u8ddf\u968f\u76ae\u80a4", "\u73bb\u7483",
                "\u5b9e\u8272", "\u63cf\u8fb9"};
        int cur = OxMode.getComposerMaterial();
        OxDialog.Item[] items = new OxDialog.Item[names.length];
        for (int i = 0; i < names.length; i++) {
            items[i] = new OxDialog.Item(names[i], false, i == cur);
        }
        OxDialog.sheet(this, "\u8f93\u5165\u6846\u6750\u8d28", items, which -> {
            if (which < 0 || which >= names.length) return;
            OxMode.setComposerMaterial(which);
            rebuild();
        });
    }

    private void pickScale() {
        float cur = OxMode.getBodyScale();
        OxDialog.Item[] items = new OxDialog.Item[SCALES.length];
        for (int i = 0; i < SCALES.length; i++) {
            items[i] = new OxDialog.Item(SCALE_NAMES[i], false,
                    Math.abs(SCALES[i] - cur) < 0.01f);
        }
        OxDialog.sheet(this, "字号", items, which -> {
            if (which < 0 || which >= SCALES.length) return;
            OxMode.setBodyScale(SCALES[which]);
            rebuild();
        });
    }

    @NonNull
    private TextView sectionTitle(@NonNull String text) {
        TextView t = new TextView(this);
        t.setText(text);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
        t.setTypeface(OxFonts.medium(this));
        t.setIncludeFontPadding(false);
        t.setTextColor(color("muted", 0xFF666D60));
        t.setPadding(dp(20), 0, dp(20), dp(8));
        return t;
    }

    @NonNull
    private LinearLayout card() {
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        android.graphics.drawable.GradientDrawable bg =
                new android.graphics.drawable.GradientDrawable();
        bg.setShape(android.graphics.drawable.GradientDrawable.RECTANGLE);
        bg.setColor(color("surface", 0xFFFFFDF7));
        bg.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_CARD));
        c.setBackground(bg);
        return c;
    }

    @NonNull
    private View row(@NonNull String label, @NonNull String value,
                     @NonNull Runnable onClick) {
        LinearLayout r = new LinearLayout(this);
        r.setOrientation(LinearLayout.HORIZONTAL);
        r.setGravity(Gravity.CENTER_VERTICAL);
        r.setPadding(dp(16), dp(14), dp(16), dp(14));
        r.setMinimumHeight(dp(52));
        r.setClickable(true);
        r.setFocusable(true);
        r.setContentDescription(label + "，" + value);
        r.setOnClickListener(v -> onClick.run());
        OxMotion.press(r);

        TextView l = new TextView(this);
        l.setText(label);
        l.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f);
        l.setTypeface(OxFonts.regular(this));
        l.setIncludeFontPadding(false);
        l.setTextColor(color("foreground", 0xFF0A251F));
        r.addView(l, new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        TextView v = new TextView(this);
        v.setText(value);
        v.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        v.setTypeface(OxFonts.regular(this));
        v.setIncludeFontPadding(false);
        v.setTextColor(color("muted", 0xFF666D60));
        r.addView(v, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        return r;
    }

    @NonNull
    private View infoRow(@NonNull String label, @NonNull String value) {
        LinearLayout r = new LinearLayout(this);
        r.setOrientation(LinearLayout.HORIZONTAL);
        r.setGravity(Gravity.CENTER_VERTICAL);
        r.setPadding(dp(16), dp(14), dp(16), dp(14));

        TextView l = new TextView(this);
        l.setText(label);
        l.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f);
        l.setTypeface(OxFonts.regular(this));
        l.setIncludeFontPadding(false);
        l.setTextColor(color("foreground", 0xFF0A251F));
        r.addView(l, new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        TextView v = new TextView(this);
        v.setText(value);
        v.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        v.setTypeface(OxFonts.regular(this));
        v.setIncludeFontPadding(false);
        v.setTextColor(color("muted", 0xFF666D60));
        r.addView(v, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        return r;
    }

    @NonNull
    private View divider() {
        View v = new View(this);
        v.setBackgroundColor(color("borderColor", 0xFFDAD9CD));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, Math.max(1, dp(0.5f)));
        lp.leftMargin = dp(16);
        lp.rightMargin = dp(16);
        v.setLayoutParams(lp);
        return v;
    }

    @NonNull
    private View gap(float d) {
        View v = new View(this);
        v.setLayoutParams(new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(d)));
        return v;
    }

    @NonNull
    private LinearLayout.LayoutParams cardLp() {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.leftMargin = dp(16);
        lp.rightMargin = dp(16);
        return lp;
    }

    private int color(@NonNull String key, int fallback) {
        try {
            return SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null)
                    .color(key, fallback);
        } catch (Throwable t) {
            return fallback;
        }
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }
}
