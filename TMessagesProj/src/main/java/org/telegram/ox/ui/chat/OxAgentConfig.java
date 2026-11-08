package org.telegram.ox.ui.chat;

import android.app.Activity;
import android.content.Context;
import android.text.InputType;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxAgent;
import org.telegram.ox.OxAgentStore;
import org.telegram.ox.OxHarnessAdapter;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * Agent 配置页。三种接入都在这里配。
 *
 * <p>形态一（API 直连）：填 Base URL + API Key + 模型名。
 * <p>形态二（OxLinux + harness）：选 harness 类型，填桥接地址和 token。
 * <p>形态三（其他设备）：选 device，填设备地址（传输层还没实现，会明确报错）。
 */
public final class OxAgentConfig {

    private static final float PAD = 20f;
    private static final float GAP = 14f;
    private static final float FIELD_H = 46f;
    private static final float LABEL_SP = 12f;
    private static final float FIELD_SP = 14f;

    private OxAgentConfig() {
    }

    /** 打开配置页。保存后回调。 */
    public static void show(@NonNull Activity activity, @NonNull OxAgent agent,
                            @Nullable Runnable onSaved) {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int bg = page.color("background", 0xFFF6F2E9);
        int fg = page.color("foreground", 0xFF0A251F);
        int muted = page.color("muted", 0xFF666D60);
        int surface = page.color("surface", 0xFFFFFCF3);
        int accent = page.color("accent", 0xFFC8EF6A);
        int onAccent = page.color("accentOn", 0xFF141210);

        ScrollView scroll = new ScrollView(activity);
        scroll.setBackgroundColor(org.telegram.ox.ui.shell.OxMaterial.enabled()?0:bg);
        LinearLayout col = new LinearLayout(activity);
        col.setOrientation(LinearLayout.VERTICAL);
        col.setPadding(dp(activity, PAD), dp(activity, PAD), dp(activity, PAD), dp(activity, PAD));

        // 顶部：返回 + 标题
        LinearLayout header = new LinearLayout(activity);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);

        TextView back = new TextView(activity);
        back.setText("\u2039");
        back.setTextSize(TypedValue.COMPLEX_UNIT_SP, 26);
        back.setTextColor(fg);
        back.setIncludeFontPadding(false);
        back.setGravity(Gravity.CENTER);
        back.setClickable(true);
        back.setContentDescription("返回");
        back.setFocusable(true);
        header.addView(back, new LinearLayout.LayoutParams(
                dp(activity, 40), dp(activity, 40)));

        TextView title = new TextView(activity);
        title.setText("Agent \u63a5\u5165");
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, 17);
        title.setTypeface(OxFonts.medium(activity));
        title.setTextColor(fg);
        title.setIncludeFontPadding(false);
        header.addView(title, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        col.addView(header, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, 48)));

        // Dialog 先建出来，后面的返回和保存都要用它
        final android.app.Dialog d = new android.app.Dialog(activity);
        org.telegram.ox.ui.shell.OxPresentation.own(d,activity);
        d.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE);
        back.setOnClickListener(v -> d.dismiss());

        // ── 接入形态 ──
        col.addView(label(activity, "接入方式", muted));
        final String[] harness = { agent.harness == null ? OxHarnessAdapter.API : agent.harness };
        TextView harnessBtn = button(activity, OxHarnessAdapter.label(harness[0]), surface, fg);
        org.telegram.ox.ui.shell.OxAction.apply(harnessBtn,org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        harnessBtn.setOnClickListener(v -> {
            String[] ids = OxHarnessAdapter.ids().toArray(new String[0]);
            String[] labels = new String[ids.length];
            for (int i = 0; i < ids.length; i++) labels[i] = OxHarnessAdapter.label(ids[i]);
            // 12 种接入方式，用 L3 底部面板，可滚动。
            org.telegram.ox.ui.component.OxDialog.Item[] items =
                    new org.telegram.ox.ui.component.OxDialog.Item[labels.length];
            for (int i = 0; i < labels.length; i++) {
                items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                        labels[i], false, ids[i].equals(harness[0]));
            }
            OxDialog.sheet(activity, "接入方式", items, which -> {
                harness[0] = ids[which];
                harnessBtn.setText(labels[which]);
            });
        });
        col.addView(harnessBtn, fieldLp(activity));

        // ── API 直连字段 ──
        col.addView(label(activity, "Base URL（API 直连用）", muted));
        EditText baseUrl = field(activity, agent.baseUrl, "https://api.deepseek.com", surface, fg, muted);
        col.addView(baseUrl, fieldLp(activity));

        col.addView(label(activity, "API Key", muted));
        EditText apiKey = field(activity, agent.apiKey, "sk-...", surface, fg, muted);
        apiKey.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
        col.addView(apiKey, fieldLp(activity));

        col.addView(label(activity, "模型名", muted));
        EditText model = field(activity, agent.model, "deepseek-chat", surface, fg, muted);
        col.addView(model, fieldLp(activity));

        // ── harness 字段 ──
        col.addView(label(activity, "Harness 桥接地址（形态二用）", muted));
        EditText endpoint = field(activity, agent.harnessEndpoint, "http://127.0.0.1:8765", surface, fg, muted);
        col.addView(endpoint, fieldLp(activity));

        col.addView(label(activity, "Harness Token", muted));
        EditText token = field(activity, agent.harnessToken, "可选", surface, fg, muted);
        token.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
        col.addView(token, fieldLp(activity));

        // ── 保存 ──
        TextView save = button(activity, "保存", accent, onAccent);
        org.telegram.ox.ui.shell.OxAction.apply(save,org.telegram.ox.ui.shell.OxAction.Role.PRIMARY);
        LinearLayout.LayoutParams saveLp = fieldLp(activity);
        saveLp.topMargin = dp(activity, 24);
        save.setOnClickListener(v -> {
            agent.harness = harness[0];
            agent.baseUrl = baseUrl.getText().toString().trim();
            agent.apiKey = apiKey.getText().toString().trim();
            agent.model = model.getText().toString().trim();
            agent.harnessEndpoint = endpoint.getText().toString().trim();
            agent.harnessToken = token.getText().toString().trim();
            try {
                OxAgentStore.saveAgent(agent);
                OxAgent stored=OxAgentStore.loadAgent(agent.id);
                if(stored==null||!java.util.Objects.equals(stored.harness,agent.harness)
                        ||!java.util.Objects.equals(stored.baseUrl,agent.baseUrl)||!java.util.Objects.equals(stored.model,agent.model))
                    throw new IllegalStateException("配置未保存");
            } catch (Throwable t) {
                org.telegram.ox.ui.component.OxDialog.toast(activity,"保存失败，请重试");return;
            }
            if (onSaved != null) onSaved.run();
            d.dismiss();
        });
        col.addView(save, saveLp);

        scroll.addView(col, new ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        if (org.telegram.ox.ui.shell.OxMaterial.enabled())
            org.telegram.ox.ui.shell.OxPopupSurface.apply(scroll,activity.getWindow().getDecorView(),30,SkinEngine.isDark());
        d.setContentView(scroll);
        if (d.getWindow() != null) {
            d.getWindow().setBackgroundDrawable(
                    new android.graphics.drawable.ColorDrawable(bg));
            d.getWindow().setLayout(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT);
        }
        d.show();
        if(d.getWindow()!=null)d.getWindow().setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
        if (org.telegram.ox.ui.shell.OxMaterial.enabled() && d.getWindow()!=null) {
            d.getWindow().setBackgroundDrawableResource(android.R.color.transparent);
            d.getWindow().setLayout(-1,-1);
        }
        // 弹窗进场动画：0.92→1 弹簧缩放 + 淡入
        org.telegram.ox.ui.motion.OxMotion.dialogIn(col);
    }

    private static TextView label(Context c, String text, int color) {
        TextView t = new TextView(c);
        t.setText(text);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, LABEL_SP);
        t.setTypeface(OxFonts.regular(c));
        t.setTextColor(color);
        t.setIncludeFontPadding(false);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(c, GAP);
        lp.bottomMargin = dp(c, 6);
        t.setLayoutParams(lp);
        return t;
    }

    private static EditText field(Context c, @Nullable String value, String hint,
                                  int bg, int fg, int muted) {
        EditText e = new EditText(c);
        e.setText(value == null ? "" : value);
        e.setHint(hint);
        e.setHintTextColor(muted);
        e.setTextColor(fg);
        e.setTextSize(TypedValue.COMPLEX_UNIT_SP, FIELD_SP);
        e.setTypeface(OxFonts.regular(c));
        e.setIncludeFontPadding(false);
        e.setSingleLine(true);
        e.setPadding(dp(c, 14), 0, dp(c, 14), 0);
        android.graphics.drawable.GradientDrawable d =
                new android.graphics.drawable.GradientDrawable();
        d.setShape(android.graphics.drawable.GradientDrawable.RECTANGLE);
        d.setColor(bg);
        d.setCornerRadius(dp(c, 12));
        e.setBackground(d);
        return e;
    }

    private static TextView button(Context c, String text, int bg, int fg) {
        TextView t = new TextView(c);
        t.setText(text);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, FIELD_SP);
        t.setTypeface(OxFonts.medium(c));
        t.setTextColor(fg);
        t.setIncludeFontPadding(false);
        t.setGravity(Gravity.CENTER);
        android.graphics.drawable.GradientDrawable d =
                new android.graphics.drawable.GradientDrawable();
        d.setShape(android.graphics.drawable.GradientDrawable.RECTANGLE);
        d.setColor(bg);
        d.setCornerRadius(dp(c, 12));
        t.setBackground(d);
        t.setClickable(true);
        t.setContentDescription("配置项");
        t.setFocusable(true);
        return t;
    }

    private static LinearLayout.LayoutParams fieldLp(Context c) {
        return new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, Math.max(dp(c, FIELD_H),Math.round(22*c.getResources().getDisplayMetrics().scaledDensity)+dp(c,20)));
    }

    private static int dp(Context c, float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, c.getResources().getDisplayMetrics()));
    }
}
