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

import org.telegram.ox.OxAgent;
import org.telegram.ox.OxAgentStore;
import org.telegram.ox.OxLog;
import org.telegram.ox.OxMode;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.component.OxNumberField;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.shell.OxInsets;
import org.telegram.ox.ui.shell.OxMaterialActivity;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * 高级设置：Provider 与生成参数。
 *
 * <p>从 Agent 资料编辑器里搬出来的（E03）。理由：改名字、换头像跟调温度
 * 是两件不同频率的事——前者偶尔一次，后者调模型时才动。混在一个表单里，
 * 用户每次改名字都要划过一堆参数。
 *
 * <p>参数按 Agent 存。没选 Agent 时明确说「先选一个 Agent」，不显示一堆
 * 改不动的控件。
 */
public class OxAdvancedPage extends OxMaterialActivity {

    /** 生成参数下限与上限。超出的值不写盘。 */
    private static final double TEMP_MIN = 0.0;
    private static final double TEMP_MAX = 2.0;
    private static final int TOKENS_MIN = 64;
    private static final int TOKENS_MAX = 200000;

    @Nullable private String agentId;
    @Nullable private OxAgent agent;
    private LinearLayout content;

    @Override
    protected void onCreate(@Nullable Bundle b) {
        super.onCreate(b);
        org.telegram.ox.ui.settings.OxSettingsActivity.loadSkinIfNeeded(this);
        agentId = b == null ? getIntent().getStringExtra("agent_id")
                : b.getString("advanced.agent");
        if (agentId != null) agent = OxAgentStore.loadAgent(agentId);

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

    @Override
    protected void onSaveInstanceState(@NonNull Bundle out) {
        super.onSaveInstanceState(out);
        out.putString("advanced.agent", agentId);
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
        title.setText("高级设置");
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f);
        title.setTypeface(OxFonts.medium(this));
        title.setIncludeFontPadding(false);
        title.setTextColor(color("foreground", 0xFF0A251F));
        title.setGravity(Gravity.CENTER);
        header.addView(title, new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // 右侧占位，保证标题光学居中。
        View spacer = new View(this);
        header.addView(spacer, new LinearLayout.LayoutParams(dp(44), dp(44)));
        return header;
    }

    private void rebuild() {
        content.removeAllViews();
        if (agent == null) {
            TextView empty = new TextView(this);
            empty.setText("先选一个 Agent，再调它的生成参数。");
            empty.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f);
            empty.setTypeface(OxFonts.regular(this));
            empty.setIncludeFontPadding(false);
            empty.setTextColor(color("muted", 0xFF666D60));
            empty.setGravity(Gravity.CENTER);
            empty.setPadding(0, dp(60), 0, 0);
            content.addView(empty, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
            return;
        }

        content.addView(sectionTitle("接入"));
        LinearLayout providerCard = card();
        providerCard.addView(infoRow("Provider", agent.providerId == null
                || agent.providerId.isEmpty() ? "未配置" : agent.providerId));
        providerCard.addView(divider());
        providerCard.addView(infoRow("模型", agent.model == null
                || agent.model.isEmpty() ? "未配置" : agent.model));
        content.addView(providerCard, cardLp());

        content.addView(gap(org.telegram.ox.ui.shell.OxSpace.LOOSE));
        content.addView(sectionTitle("生成参数"));
        LinearLayout params = card();

        // 越界时明确告知，不静默改值（C03）。
        //
        // 原来输入 999 会被悄悄改成 2，界面只显示「2」，用户不知道
        // 自己输的东西为什么没生效。现在越界先弹一句「超出范围，
        // 已取 2」，再落值。
        params.addView(numberRow("温度", String.valueOf(agent.temperature),
                "0 到 2。越高越发散，越低越稳定。", v -> {
                    double raw = parseDouble(v, agent.temperature);
                    double t = Math.max(TEMP_MIN, Math.min(TEMP_MAX, raw));
                    if (Math.abs(t - raw) > 0.0001) {
                        OxDialog.toast(this, "温度范围 " + fmt(TEMP_MIN) + " 到 "
                                + fmt(TEMP_MAX) + "，已取 " + fmt(t));
                    }
                    agent.temperature = t;
                    save();
                }));
        params.addView(divider());
        params.addView(numberRow("最大 token", String.valueOf(agent.maxTokens),
                "单次回复的上限。", v -> {
                    int raw = (int) parseDouble(v, agent.maxTokens);
                    int n = Math.max(TOKENS_MIN, Math.min(TOKENS_MAX, raw));
                    if (n != raw) {
                        OxDialog.toast(this, "最大 token 范围 " + TOKENS_MIN + " 到 "
                                + TOKENS_MAX + "，已取 " + n);
                    }
                    agent.maxTokens = n;
                    save();
                }));
        content.addView(params, cardLp());

        content.addView(gap(org.telegram.ox.ui.shell.OxSpace.LOOSE));
        content.addView(sectionTitle("说明"));
        LinearLayout note = card();
        note.addView(infoRow("作用范围", "只影响这个 Agent"));
        note.addView(divider());
        note.addView(infoRow("保存", "改完立即写入"));
        content.addView(note, cardLp());
    }

    /** 数字行：点一下弹输入框，带边界校验。 */
    @NonNull
    private View numberRow(@NonNull String label, @NonNull String value,
                           @NonNull String hint, @NonNull OnValue onValue) {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(16), dp(14), dp(16), dp(14));
        row.setClickable(true);
        row.setFocusable(true);
        row.setContentDescription(label + "，" + value);

        LinearLayout col = new LinearLayout(this);
        col.setOrientation(LinearLayout.VERTICAL);

        TextView name = new TextView(this);
        name.setText(label);
        name.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f);
        name.setTypeface(OxFonts.regular(this));
        name.setIncludeFontPadding(false);
        name.setTextColor(color("foreground", 0xFF0A251F));
        col.addView(name, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        TextView sub = new TextView(this);
        sub.setText(hint);
        sub.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f);
        sub.setTypeface(OxFonts.regular(this));
        sub.setIncludeFontPadding(false);
        sub.setTextColor(color("muted", 0xFF666D60));
        LinearLayout.LayoutParams subLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        subLp.topMargin = dp(3);
        col.addView(sub, subLp);

        row.addView(col, new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        TextView v = new TextView(this);
        v.setText(value);
        v.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f);
        v.setTypeface(OxFonts.medium(this));
        v.setIncludeFontPadding(false);
        v.setTextColor(color("accentText", 0xFF567500));
        row.addView(v, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        row.setOnClickListener(x -> OxDialog.prompt(this, label, value, text -> {
            if (text == null) return;
            onValue.onValue(text.trim());
            rebuild();
        }));
        OxMotion.press(row);
        return row;
    }

    /** 值回调。 */
    private interface OnValue {
        void onValue(@NonNull String raw);
    }

    /** 数字转成不带多余小数点的字符串（0.0 → "0"，2.0 → "2"）。 */
    @NonNull
    private static String fmt(double v) {
        if (Math.abs(v - Math.rint(v)) < 0.0001) return String.valueOf((long) Math.rint(v));
        return String.valueOf(v);
    }

    private static double parseDouble(@NonNull String raw, double fallback) {
        try {
            return Double.parseDouble(raw);
        } catch (Throwable t) {
            return fallback;
        }
    }

    private void save() {
        if (agent == null) return;
        try {
            OxAgentStore.saveAgent(agent);
            // 读回来确认真的写进去了，不假装成功。
            OxAgent back = OxAgentStore.loadAgent(agent.id);
            if (back == null || Math.abs(back.temperature - agent.temperature) > 0.0001
                    || back.maxTokens != agent.maxTokens) {
                OxDialog.toast(this, "保存失败，请重试");
            }
        } catch (Throwable t) {
            OxLog.e("OxAdvancedPage", "保存失败", t);
            OxDialog.toast(this, "保存失败：" + t.getMessage());
        }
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
    private View infoRow(@NonNull String label, @NonNull String value) {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(16), dp(14), dp(16), dp(14));

        TextView l = new TextView(this);
        l.setText(label);
        l.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f);
        l.setTypeface(OxFonts.regular(this));
        l.setIncludeFontPadding(false);
        l.setTextColor(color("foreground", 0xFF0A251F));
        row.addView(l, new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        TextView v = new TextView(this);
        v.setText(value);
        v.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        v.setTypeface(OxFonts.regular(this));
        v.setIncludeFontPadding(false);
        v.setTextColor(color("muted", 0xFF666D60));
        row.addView(v, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        return row;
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
    private View gap(float dp) {
        View v = new View(this);
        v.setLayoutParams(new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(dp)));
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
