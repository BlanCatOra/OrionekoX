package org.telegram.ox.ui.settings;

import org.telegram.ox.OxRuntime;

import android.content.Intent;
import android.content.res.ColorStateList;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;

import org.telegram.ox.OxMode;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.shell.OxAction;
import org.telegram.ox.ui.shell.OxInsets;
import org.telegram.ox.ui.shell.OxMaterial;
import org.telegram.ox.ui.shell.OxMaterialActivity;
import org.telegram.ox.ui.shell.OxMaterialScene;
import org.telegram.ox.ui.shell.OxSplashActivity;
import org.telegram.ox.ui.skin.SkinEngine;

/** Dedicated welcome-page preferences. Navigation back leaves the existing welcome draft intact. */
public final class OxStartupSettingsActivity extends OxMaterialActivity {

    /** D-03：状态文字，勾选应用后要就地刷新。 */
    @androidx.annotation.Nullable private TextView stateView;
    private OxMaterialScene scene;
    private LinearLayout column;
    private TextView error;
    private boolean saving;
    private final Runnable refreshAtMidnight = () -> {
        if (isFinishing() || isDestroyed()) return;
        render();
        scheduleMidnight();
    };

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        scene = new OxMaterialScene(this, "settings");
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.addView(header(), new LinearLayout.LayoutParams(-1, dp(56)));
        ScrollView scroll = new ScrollView(this);
        scroll.setVerticalScrollBarEnabled(false);
        scroll.setClipToPadding(false);
        column = new LinearLayout(this);
        column.setOrientation(LinearLayout.VERTICAL);
        column.setPadding(dp(20), dp(16), dp(20), dp(28));
        scroll.addView(column, new ScrollView.LayoutParams(-1, -2));
        root.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1));
        scene.addView(root, new FrameLayout.LayoutParams(-1, -1));
        setContentView(scene);
        OxInsets.edgeToEdge(this);
        OxInsets.applyBoth(scene);
        render();
        OxMotion.fadeSlideInX(root, OxMotion.PAGE_ENTER_DX);
    }

    private View header() {
        LinearLayout header = new LinearLayout(this);
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(12), 0, dp(12), 0);
        ImageView back = new ImageView(this);
        back.setContentDescription("返回");
        back.setImageDrawable(new OxIconDrawable(OxIcons.get("back")));
        back.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        back.setPadding(dp(12), dp(12), dp(12), dp(12));
        back.setOnClickListener(v -> finish());
        header.addView(back, new LinearLayout.LayoutParams(dp(44), dp(44)));
        OxAction.apply(back, OxAction.Role.SECONDARY);
        TextView title = text("启动页", 18, true);
        title.setGravity(Gravity.CENTER);
        header.addView(title, new LinearLayout.LayoutParams(0, -2, 1));
        header.addView(new View(this), new LinearLayout.LayoutParams(dp(44), dp(44)));
        return header;
    }

    private void render() {
        column.removeAllViews();
        boolean dark = SkinEngine.isDark();
        if (!OxMaterial.enabled()) scene.setBackgroundColor(SkinEngine.resolve(
                "page", null, SkinEngine.STATE_DEFAULT, null).color("background", dark ? 0xFF111315 : 0xFFF5F5F7));
        else scene.setBackground(null);
        TextView lead = text("以喜欢的方式，开始。", 23, true);
        column.addView(lead);
        TextView detail = text("欢迎页会展示本机的在一起天数与日记。没有记录时，保留真实的空状态。", 14, false);
        detail.setTextColor(OxMaterial.muted(dark));
        detail.setLineSpacing(dp(4), 1);
        detail.setPadding(0, dp(12), 0, dp(24));
        column.addView(detail);
        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        if (OxMaterial.enabled()) {
            OxMaterial.apply(card, OxMaterial.settingsGroup(OxMode.getMaterialStudy()), OxMaterial.surface(dark), 0);
        } else {
            GradientDrawable bg = new GradientDrawable();
            bg.setColor(SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null)
                    .color("surface", dark ? 0xFF292C30 : 0xFFFFFFFF));
            bg.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_CARD));
            card.setBackground(bg);
        }
        card.addView(toggle("启动时显示欢迎页", "关闭后直接进入首页，也可以随时在这里预览。",
                OxMode.isSplashEnabled(), checked -> save(false, checked)));
        View divider = new View(this);
        divider.setBackgroundColor(dark ? 0x22FFFFFF : 0x1F000000);
        LinearLayout.LayoutParams dividerLp = new LinearLayout.LayoutParams(-1, dp(1));
        dividerLp.setMargins(dp(16), 0, dp(16), 0);
        card.addView(divider, dividerLp);
        // M2.9：把「仅今日」升级成完整的显示政策（仅今日 / 7 天 / 30 天 / 永久），
        // 并且只在这一页里存在——欢迎页上不再有第二个开关。
        card.addView(policyRow(), new LinearLayout.LayoutParams(-1, -2));
        column.addView(card, new LinearLayout.LayoutParams(-1, -2));

        // D-03：勾选启动页展示哪些应用，每次随机展示其中一个。
        TextView appsTitle = text("启动页展示", 13, false);
        appsTitle.setTextColor(OxMaterial.muted(dark));
        appsTitle.setPadding(dp(4), dp(20), dp(4), dp(10));
        column.addView(appsTitle);

        LinearLayout appsCard = new LinearLayout(this);
        appsCard.setOrientation(LinearLayout.VERTICAL);
        if (OxMaterial.enabled()) {
            OxMaterial.apply(appsCard, OxMaterial.settingsGroup(OxMode.getMaterialStudy()),
                    OxMaterial.surface(dark), 0);
        } else {
            GradientDrawable bg = new GradientDrawable();
            bg.setColor(SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null)
                    .color("surface", dark ? 0xFF292C30 : 0xFFFFFFFF));
            bg.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_CARD));
            appsCard.setBackground(bg);
        }
        java.util.List<String> picked = new java.util.ArrayList<>(
                org.telegram.ox.OxSplashApps.selected(this));
        org.telegram.ox.OxSplashApps.App[] apps = org.telegram.ox.OxSplashApps.ALL;
        for (int i = 0; i < apps.length; i++) {
            if (i > 0) {
                View d = new View(this);
                d.setBackgroundColor(dark ? 0x22FFFFFF : 0x1F000000);
                LinearLayout.LayoutParams dLp = new LinearLayout.LayoutParams(-1, dp(1));
                dLp.setMargins(dp(16), 0, dp(16), 0);
                appsCard.addView(d, dLp);
            }
            final String appId = apps[i].id;
            final boolean on = picked.contains(appId);
            appsCard.addView(toggle(apps[i].label, null, on, checked -> {
                if (checked) {
                    if (!picked.contains(appId)) picked.add(appId);
                } else {
                    picked.remove(appId);
                }
                org.telegram.ox.OxSplashApps.setSelected(this, picked);
                // 勾选后立刻刷新状态文字，不用重启。
                int n = org.telegram.ox.OxSplashApps.selected(this).size();
                stateView.setText(n == 0 ? "未勾选任何应用，启动页不展示应用卡片。"
                        : "启动页随机展示 " + n + " 个应用之一。");
            }), new LinearLayout.LayoutParams(-1, -2));
        }
        column.addView(appsCard, new LinearLayout.LayoutParams(-1, -2));
        String policy = OxMode.getSplashPolicy();
        String until = OxMode.getSplashSkipUntil();
        String suppressedText;
        if (org.telegram.ox.OxStartupPolicy.POLICY_FOREVER.equals(policy)) {
            suppressedText = "以后不再展示欢迎页；在这里改回「每次都显示」即可恢复。";
        } else if (org.telegram.ox.OxStartupPolicy.POLICY_TODAY.equals(policy)) {
            suppressedText = "今天将直接进入首页；本地日期跨天后自动恢复。";
        } else if (until != null && !until.isEmpty()) {
            suppressedText = "将不再展示到 " + until + "（含当天），按设备本地日期判定。";
        } else {
            suppressedText = "下次启动将展示欢迎页。";
        }
        stateView = text(OxMode.isSplashEnabled()
                ? suppressedText
                : "欢迎页已关闭。开启后继续按上面的展示政策执行。", 13, false);
        stateView.setTextColor(OxMaterial.muted(dark));
        stateView.setLineSpacing(dp(4), 1);
        stateView.setPadding(dp(4), dp(14), dp(4), dp(24));
        column.addView(stateView);
        TextView preview = text("预览欢迎页", 15, true);
        preview.setContentDescription("预览欢迎页");
        preview.setGravity(Gravity.CENTER);
        preview.setOnClickListener(v -> startActivity(new Intent(this, OxSplashActivity.class)
                .putExtra(OxSplashActivity.EXTRA_PREVIEW, true)));
        preview.setEnabled(!saving);
        column.addView(preview, new LinearLayout.LayoutParams(-1, -2));
        OxAction.apply(preview, OxAction.Role.PRIMARY);
        preview.setMinimumHeight(dp(48));
        OxMotion.press(preview);
        error = text("", 13, false);
        error.setTextColor(dark ? 0xFFFF8A85 : 0xFFB42332);
        error.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        error.setPadding(dp(4), dp(16), dp(4), 0);
        error.setVisibility(View.GONE);
        column.addView(error);
        OxMaterialScene.styleSystemBars(this, dark);
    }

    private interface Checked { void changed(boolean checked); }

    private View toggle(String title, String summary, boolean checked, Checked onChange) {
        LinearLayout row = new LinearLayout(this);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(16), dp(16), dp(16), dp(16));
        row.setMinimumHeight(dp(88));
        LinearLayout copy = new LinearLayout(this);
        copy.setOrientation(LinearLayout.VERTICAL);
        TextView label = text(title, 15, true);
        copy.addView(label);
        // D-04：副标题可以为空。
        //
        // 跨日后自动恢复。」是啰嗦——标题已经说了这个开关做什么，
        // 副标题再解释一遍是重复。
        //
        // 判断标准（D-04）：副标题如果描述「一个可执行的动作」就做成
        // 按钮/开关；描述「后果/限制」才留。这句是前者，删。
        if (summary != null && !summary.isEmpty()) {
            TextView hint = text(summary, 13, false);
            hint.setTextColor(OxMaterial.muted(SkinEngine.isDark()));
            hint.setLineSpacing(dp(3), 1);
            hint.setPadding(0, dp(6), dp(16), 0);
            copy.addView(hint);
        }
        row.addView(copy, new LinearLayout.LayoutParams(0, -2, 1));
        Switch control = new Switch(this);
        control.setShowText(false);
        control.setChecked(checked);
        control.setContentDescription(title);
        control.setMinimumWidth(dp(48));
        control.setMinimumHeight(dp(48));
        int accent = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null)
                .color("accent", SkinEngine.isDark() ? 0xFFC8EF6A : 0xFF486A24);
        control.setThumbTintList(new ColorStateList(new int[][]{new int[]{android.R.attr.state_checked}, new int[]{}},
                new int[]{accent, OxMaterial.muted(SkinEngine.isDark())}));
        control.setTrackTintList(new ColorStateList(new int[][]{new int[]{android.R.attr.state_checked}, new int[]{}},
                new int[]{(accent & 0xFFFFFF) | 0x66000000, SkinEngine.isDark() ? 0x33FFFFFF : 0x22000000}));
        control.setEnabled(!saving);
        control.setOnCheckedChangeListener((button, value) -> onChange.changed(value));
        row.addView(control, new LinearLayout.LayoutParams(-2, -2));
        row.setOnClickListener(v -> control.setChecked(!control.isChecked()));
        row.setEnabled(!saving);
        return row;
    }

    /** M2.9：显示政策选择行（值 + 箭头，点开底部面板）。 */
    private View policyRow() {
        LinearLayout row = new LinearLayout(this);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(16), dp(16), dp(16), dp(16));
        row.setMinimumHeight(dp(56));
        TextView label = text("不再展示", 15, true);
        row.addView(label, new LinearLayout.LayoutParams(0, -2, 1));
        TextView value = text(org.telegram.ox.OxStartupPolicy.policyLabel(
                OxMode.getSplashPolicy()), 13, false);
        value.setTextColor(OxMaterial.muted(SkinEngine.isDark()));
        row.addView(value, new LinearLayout.LayoutParams(-2, -2));
        // D09=A / M5.6：这一行是本页弹出选择器，用 ▾ 而不是跳页的 ›。
        TextView chev = new TextView(this);
        chev.setText("\u25be");
        chev.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12);
        chev.setIncludeFontPadding(false);
        chev.setTextColor(OxMaterial.muted(SkinEngine.isDark()));
        LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(-2, -2);
        clp.leftMargin = dp(8);
        row.addView(chev, clp);
        row.setEnabled(!saving);
        row.setContentDescription("不再展示：" + value.getText());
        row.setOnClickListener(v -> pickPolicy());
        OxMotion.press(row);
        return row;
    }

    /** M2.9：选择显示政策。 */
    private void pickPolicy() {
        if (saving) return;
        java.util.List<String> policies = org.telegram.ox.OxStartupPolicy.POLICIES;
        String current = OxMode.getSplashPolicy();
        org.telegram.ox.ui.component.OxDialog.Item[] items =
                new org.telegram.ox.ui.component.OxDialog.Item[policies.size()];
        for (int i = 0; i < policies.size(); i++) {
            items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                    org.telegram.ox.OxStartupPolicy.policyLabel(policies.get(i)),
                    false, policies.get(i).equals(current));
        }
        org.telegram.ox.ui.component.OxDialog.sheet(this, "不再展示", items, which -> {
            if (which < 0 || which >= policies.size()) return;
            savePolicy(policies.get(which));
        });
    }

    /** 保存政策；失败回滚提示，成功后刷新文案。 */
    private void savePolicy(String policy) {
        if (saving) return;
        saving = true;
        render();
        OxRuntime.io().execute(() -> {
            boolean saved = OxMode.saveSplashPolicy(policy);
            runOnUiThread(() -> {
                saving = false;
                if (isFinishing() || isDestroyed()) return;
                render();
                if (!saved) {
                    error.setText("未能保存展示偏好，请重试。");
                    error.setVisibility(View.VISIBLE);
                }
            });
        });
    }

    private void save(boolean dateChoice, boolean value) {
        if (saving) return;
        saving = true;
        render();
        OxRuntime.io().execute(() -> {
            boolean saved = dateChoice ? OxMode.saveSplashSkipDate(value ? OxMode.todayYmd() : "")
                    : OxMode.saveSplashEnabled(value);
            runOnUiThread(() -> {
                saving = false;
                if (isFinishing() || isDestroyed()) return;
                render();
                if (!saved) {
                    error.setText("未能保存展示偏好，请重试。");
                    error.setVisibility(View.VISIBLE);
                }
            });
        });
    }

    @Override protected void onResume() {
        super.onResume();
        if (column == null) return;
        render();
        scheduleMidnight();
    }
    private void scheduleMidnight() {
        scene.removeCallbacks(refreshAtMidnight);
        java.util.Calendar next = java.util.Calendar.getInstance();
        next.add(java.util.Calendar.DAY_OF_MONTH, 1);
        next.set(java.util.Calendar.HOUR_OF_DAY, 0);
        next.set(java.util.Calendar.MINUTE, 0);
        next.set(java.util.Calendar.SECOND, 0);
        next.set(java.util.Calendar.MILLISECOND, 0);
        scene.postDelayed(refreshAtMidnight, Math.max(1000, next.getTimeInMillis() - System.currentTimeMillis()));
    }
    @Override protected void onPause() {
        super.onPause();
        if (scene != null) scene.removeCallbacks(refreshAtMidnight);
    }
    private TextView text(String value, int size, boolean medium) {
        TextView view = new TextView(this);
        view.setText(value);
        view.setTextSize(size);
        view.setTextColor(OxMaterial.foreground(SkinEngine.isDark()));
        view.setTypeface(medium ? OxFonts.medium(this) : OxFonts.regular(this));
        view.setIncludeFontPadding(false);
        return view;
    }
    private int dp(float value) { return Math.round(value * getResources().getDisplayMetrics().density); }
}
