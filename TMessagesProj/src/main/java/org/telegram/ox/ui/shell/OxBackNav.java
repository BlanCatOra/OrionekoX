package org.telegram.ox.ui.shell;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * Q3=A / M1.8 / B01：统一子页左上角无圆圈「‹ 来源页名」返回控件与标题光学居中。
 *
 * <ul>
 *   <li>不额外套 44dp 圆形玻璃底圈；触摸区域至少 48dp 高。</li>
 *   <li>自动从来源 Activity 传递 {@link #EXTRA_SOURCE_LABEL}；未知来源回退显示「返回」。</li>
 *   <li>根任务页（{@code isTaskRoot()} 的顶层页）不显示假返回按钮。</li>
 * </ul>
 */
public final class OxBackNav {

    public static final String EXTRA_SOURCE_LABEL = "ox_back_label";
    public static final String TAG_BACK_NAV = "ox.back.nav";

    private OxBackNav() {}

    /** 解析某 Activity 自身的短名称，供跳转子页时作为「来源页名」传入。 */
    @NonNull
    public static String pageLabelOf(@NonNull Activity activity) {
        String cls = activity.getClass().getSimpleName();
        if ("OxHomeActivity".equals(cls)) return "家";
        if ("OxSplashActivity".equals(cls)) return "欢迎";
        if ("OxSettingsActivity".equals(cls)) return "设置";
        if ("OxChatActivity".equals(cls)) return "对话";
        if ("OxFilesActivity".equals(cls)) return "设定文件";
        if ("OxMemoryActivity".equals(cls)) return "记忆";
        if ("OxTerminalActivity".equals(cls)) return "终端";
        if ("OxAgentsActivity".equals(cls)) return "Agent";
        if ("OxTuneActivity".equals(cls)) return "微调";
        if ("OxSkinEditorActivity".equals(cls)) return "皮肤编辑";
        if ("OxBackupPage".equals(cls)) return "备份";
        if ("OxToolsPage".equals(cls)) return "工具";
        if ("OxSkillsPage".equals(cls)) return "技能";
        if ("OxMcpPage".equals(cls)) return "MCP";
        if ("OxWorkflowPage".equals(cls)) return "工作流";
        if ("OxSettingsSubActivity".equals(cls)) {
            Intent it = activity.getIntent();
            String page = it == null ? null : it.getStringExtra("page");
            if ("look".equals(page)) return "外观";
            if ("material".equals(page)) return "现代材质";
            if ("background".equals(page)) return "页面背景";
            if ("effects".equals(page)) return "可选特效";
            if ("chat".equals(page)) return "对话";
            if ("persona".equals(page)) return "人设";
            if ("memory".equals(page)) return "记忆设置";
            if ("privacy".equals(page)) return "隐私";
            if ("terminal".equals(page)) return "终端设置";
            return "设置";
        }
        CharSequence wt = activity.getTitle();
        if (wt != null && wt.length() > 0 && wt.length() <= 8) {
            return wt.toString();
        }
        return "返回";
    }

    /** 读取当前页面应展示的返回来源文字（未知或超长回退为「返回」）。 */
    @NonNull
    public static String resolveBackLabel(@Nullable Context context) {
        if (context instanceof Activity) {
            Intent it = ((Activity) context).getIntent();
            if (it != null) {
                String raw = it.getStringExtra(EXTRA_SOURCE_LABEL);
                if (raw != null) {
                    String clean = raw.trim();
                    if (!clean.isEmpty() && clean.length() <= 8) {
                        return clean;
                    }
                }
            }
        }
        return "返回";
    }

    /** 构建标准无圆圈「‹ 来源页名」按钮（最小触摸高度 48dp）。 */
    @NonNull
    public static LinearLayout createButton(@NonNull Context context,
                                            @Nullable String labelOverride,
                                            @NonNull Runnable onBack) {
        String label = (labelOverride != null && !labelOverride.trim().isEmpty())
                ? labelOverride.trim() : resolveBackLabel(context);
        int fg = resolveForeground();

        LinearLayout box = new LinearLayout(context);
        box.setOrientation(LinearLayout.HORIZONTAL);
        box.setGravity(Gravity.CENTER_VERTICAL);
        box.setBackground(null);
        box.setTag(TAG_BACK_NAV);
        box.setClickable(true);
        box.setFocusable(true);
        box.setMinimumHeight(dp(context, 48));
        box.setMinimumWidth(dp(context, 48));
        box.setPadding(dp(context, 6), 0, dp(context, 10), 0);
        box.setContentDescription("返回" + ("返回".equals(label) ? "" : (" " + label)));

        ImageView icon = new ImageView(context);
        icon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        icon.setImageDrawable(new OxIconDrawable(OxIcons.get("back")));
        icon.setColorFilter(fg);
        icon.setTag("backChevron");
        box.addView(icon, new LinearLayout.LayoutParams(dp(context, 18), dp(context, 18)));

        TextView tv = new TextView(context);
        tv.setText(label);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f);
        tv.setTypeface(OxFonts.regular(context));
        tv.setIncludeFontPadding(false);
        tv.setSingleLine(true);
        tv.setTextColor(fg);
        tv.setTag("backLabel");
        LinearLayout.LayoutParams tLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        tLp.leftMargin = dp(context, 2);
        box.addView(tv, tLp);

        box.setOnClickListener(v -> onBack.run());
        OxMotion.press(box);
        return box;
    }

    /** 刷新无圆圈返回按钮的前景色（深浅色/材质切换时调用）。 */
    public static void refreshColors(@NonNull View backNavView, int fg) {
        backNavView.setBackground(null);
        View chev = backNavView.findViewWithTag("backChevron");
        if (chev instanceof ImageView) ((ImageView) chev).setColorFilter(fg);
        View lbl = backNavView.findViewWithTag("backLabel");
        if (lbl instanceof TextView) ((TextView) lbl).setTextColor(fg);
    }

    /**
     * 扫描页面顶栏里旧的纯图标 {@code back}/{@code backBtn} ImageView，就地升级为无圆圈「‹ 来源页名」，
     * 并在水平三段顶栏中补偿左右宽度差，保证页面标题严格光学居中。
     */
    public static void upgradeLegacyBackButtons(@NonNull Activity activity, @NonNull View root) {
        String cls = activity.getClass().getSimpleName();
        // 首页与引导页不使用子页返回；聊天页按 Q3=A / D1 3-4 使用整体悬浮顶栏胶囊
        if ("OxHomeActivity".equals(cls) || "OxOnboardingOxActivity".equals(cls)
                || "OxSplashActivity".equals(cls) || "OxChatActivity".equals(cls)
                || "OxFlowPreviewActivity".equals(cls)) {
            return;
        }
        java.util.List<ImageView> found = new java.util.ArrayList<>();
        collectBackImages(root, found);
        boolean rootScreen = activity.isTaskRoot() && "OxAgentsActivity".equals(cls);

        for (ImageView oldBack : found) {
            if (!(oldBack.getParent() instanceof ViewGroup)) continue;
            ViewGroup parent = (ViewGroup) oldBack.getParent();
            if (rootScreen) {
                oldBack.setVisibility(View.INVISIBLE);
                oldBack.setClickable(false);
                oldBack.setBackground(null);
                continue;
            }
            int idx = parent.indexOfChild(oldBack);
            if (idx < 0) continue;

            final ImageView delegateTarget = oldBack;
            LinearLayout upgraded = createButton(activity, null, () -> {
                if (delegateTarget.hasOnClickListeners()) {
                    delegateTarget.performClick();
                } else {
                    activity.finish();
                }
            });

            ViewGroup.LayoutParams oldLp = oldBack.getLayoutParams();
            ViewGroup.LayoutParams nextLp;
            if (parent instanceof FrameLayout) {
                FrameLayout.LayoutParams flp = new FrameLayout.LayoutParams(
                        ViewGroup.LayoutParams.WRAP_CONTENT, dp(activity, 48),
                        Gravity.START | Gravity.CENTER_VERTICAL);
                nextLp = flp;
            } else if (parent instanceof LinearLayout) {
                LinearLayout.LayoutParams llp = new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.WRAP_CONTENT, dp(activity, 48));
                llp.gravity = Gravity.CENTER_VERTICAL;
                nextLp = llp;
            } else {
                nextLp = oldLp;
            }
            parent.removeViewAt(idx);
            parent.addView(upgraded, idx, nextLp);

            if (parent instanceof LinearLayout
                    && ((LinearLayout) parent).getOrientation() == LinearLayout.HORIZONTAL
                    && parent.getChildCount() >= 2) {
                balanceLinearHeaderCenter((LinearLayout) parent, upgraded);
            }
        }
    }

    private static void balanceLinearHeaderCenter(@NonNull LinearLayout header,
                                                  @NonNull View leftBack) {
        TextView centerTitle = null;
        for (int i = 0; i < header.getChildCount(); i++) {
            View c = header.getChildAt(i);
            if (c == leftBack) continue;
            if (c instanceof TextView && c.getLayoutParams() instanceof LinearLayout.LayoutParams) {
                LinearLayout.LayoutParams lp = (LinearLayout.LayoutParams) c.getLayoutParams();
                if (lp.weight > 0f) {
                    centerTitle = (TextView) c;
                    break;
                }
            }
        }
        if (centerTitle == null) return;
        final TextView titleRef = centerTitle;
        header.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> {
            int headerW = r - l;
            if (headerW <= 0) return;
            int titleLeft = titleRef.getLeft();
            int titleRight = headerW - titleRef.getRight();
            int diff = titleLeft - titleRight;
            int wantPadL = diff < 0 ? -diff : 0;
            int wantPadR = diff > 0 ? diff : 0;
            if (Math.abs(titleRef.getPaddingLeft() - wantPadL) > 1
                    || Math.abs(titleRef.getPaddingRight() - wantPadR) > 1) {
                titleRef.setPadding(wantPadL, titleRef.getPaddingTop(),
                        wantPadR, titleRef.getPaddingBottom());
            }
        });
    }

    private static void collectBackImages(@NonNull View v, @NonNull java.util.List<ImageView> out) {
        Object tag = v.getTag();
        if (TAG_BACK_NAV.equals(tag)) return;
        if (v instanceof ImageView && ("back".equals(tag) || "backBtn".equals(tag))) {
            out.add((ImageView) v);
            return;
        }
        if (v instanceof ViewGroup) {
            ViewGroup g = (ViewGroup) v;
            for (int i = 0; i < g.getChildCount(); i++) {
                collectBackImages(g.getChildAt(i), out);
            }
        }
    }

    private static int resolveForeground() {
        if (OxMaterial.enabled()) {
            return OxMaterial.foreground(SkinEngine.isDark());
        }
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        return page.color("foreground", SkinEngine.isDark() ? 0xFFF2F4F5 : 0xFF0A251F);
    }

    private static int dp(@NonNull Context c, float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, c.getResources().getDisplayMetrics()));
    }
}
