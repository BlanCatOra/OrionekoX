package org.telegram.ox.ui.agents;

import android.app.Activity;
import android.app.Dialog;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowManager;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxAgent;
import org.telegram.ox.OxAgentStore;
import org.telegram.ox.OxMode;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.shell.OxMaterial;
import org.telegram.ox.ui.shell.OxPopupSurface;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * M3.7：新建 Agent 面板。
 *
 * <p>两条入口（首页胶囊弹层、Agent 列表的「＋」）共用同一个底部面板：
 * <ul>
 *   <li>默认 peek 高度，拖抓手上滑展开、下滑收起，继续下滑关闭；</li>
 *   <li>抓手只负责拖拽——点它不会触发「创建」，避免拖动误新增；</li>
 *   <li>未保存的名字会作为草稿保留，返回后再打开仍在；</li>
 *   <li>IME 抬起时面板整体上移（adjustResize），输入框和按钮都可见。</li>
 * </ul>
 */
public final class OxAgentCreateSheet {

    private static final String PREFS = "ox_agent_create";
    private static final String KEY_DRAFT = "name";
    private static final float PEEK_FRACTION = 0.46f;
    private static final float EXPANDED_FRACTION = 0.90f;

    private OxAgentCreateSheet() {
    }

    public interface OnCreated {
        void onCreated(@NonNull OxAgent agent);
    }

    public static void show(@NonNull Activity activity, @NonNull OnCreated onCreated) {
        if (activity.isFinishing()) return;
        boolean dark = SkinEngine.isDark();
        int fg = OxMaterial.foreground(dark);
        int muted = OxMaterial.muted(dark);
        int accent = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null)
                .color("accent", dark ? 0xFFC8EF6A : 0xFF4D6D2E);

        Dialog dialog = new Dialog(activity, android.R.style.Theme_Translucent_NoTitleBar);
        FrameLayout viewport = new FrameLayout(activity);
        LinearLayout panel = new LinearLayout(activity);
        panel.setOrientation(LinearLayout.VERTICAL);

        GradientDrawable bg = new GradientDrawable();
        int r = dp(activity, 16f);
        bg.setCornerRadii(new float[]{r, r, r, r, 0, 0, 0, 0});
        bg.setColor(dark ? 0xFF1B1E21 : 0xFFFFFFFF);
        panel.setBackground(bg);

        // ── 抓手（只拖拽，不点选）──
        FrameLayout grabArea = new FrameLayout(activity);
        grabArea.setContentDescription("拖动展开或收起");
        // 必须可点击，否则 View 不会把触摸交给 OnTouchListener；
        // 这里只挂拖拽处理，点击本身不触发任何动作（不会误新增）。
        grabArea.setClickable(true);
        grabArea.setFocusable(false);
        View grab = new View(activity);
        GradientDrawable gd = new GradientDrawable();
        gd.setCornerRadius(dp(activity, 2f));
        gd.setColor(dark ? 0x55FFFFFF : 0x33000000);
        grab.setBackground(gd);
        FrameLayout.LayoutParams gLp = new FrameLayout.LayoutParams(dp(activity, 36f), dp(activity, 4f));
        gLp.gravity = Gravity.CENTER_HORIZONTAL;
        gLp.topMargin = dp(activity, 10f);
        grabArea.addView(grab, gLp);
        panel.addView(grabArea, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, 44f)));

        TextView title = text(activity, "新建 Agent", 18, true, fg);
        title.setPadding(dp(activity, 24f), 0, dp(activity, 24f), dp(activity, 6f));
        panel.addView(title);

        TextView hint = text(activity, "先起个名字；创建后可继续配置接入方式与模型。", 13, false, muted);
        hint.setPadding(dp(activity, 24f), 0, dp(activity, 24f), dp(activity, 14f));
        hint.setLineSpacing(dp(activity, 3f), 1f);
        panel.addView(hint);

        EditText name = new EditText(activity);
        name.setHint("例如：写作助手");
        name.setSingleLine(true);
        name.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
        name.setIncludeFontPadding(false);
        name.setTextColor(fg);
        name.setHintTextColor(muted);
        name.setFilters(new android.text.InputFilter[]{
                new android.text.InputFilter.LengthFilter(20)});
        name.setPadding(dp(activity, 14f), dp(activity, 12f), dp(activity, 14f), dp(activity, 12f));
        GradientDrawable fieldBg = new GradientDrawable();
        fieldBg.setCornerRadius(dp(activity, 12f));
        fieldBg.setColor(dark ? 0xFF24272B : 0xFFF2EFE6);
        name.setBackground(fieldBg);
        LinearLayout.LayoutParams nameLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        nameLp.leftMargin = dp(activity, 24f);
        nameLp.rightMargin = dp(activity, 24f);
        panel.addView(name, nameLp);
        field = name;

        // 大字号/小屏时内容仍可滚动，不顶掉按钮。
        ScrollView scroll = new ScrollView(activity);
        scroll.setVerticalScrollBarEnabled(false);
        scroll.setClipToPadding(false);
        LinearLayout filler = new LinearLayout(activity);
        filler.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(filler, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        LinearLayout.LayoutParams scrollLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f);
        scrollLp.topMargin = dp(activity, 8f);
        panel.addView(scroll, scrollLp);

        LinearLayout actions = new LinearLayout(activity);
        actions.setOrientation(LinearLayout.HORIZONTAL);
        actions.setGravity(Gravity.CENTER_VERTICAL);
        actions.setPadding(dp(activity, 24f), dp(activity, 12f), dp(activity, 24f), dp(activity, 18f));

        TextView cancel = text(activity, "取消", 15, false, fg);
        cancel.setGravity(Gravity.CENTER);
        cancel.setMinHeight(dp(activity, 48f));
        cancel.setClickable(true);
        cancel.setFocusable(true);
        cancel.setContentDescription("取消");
        GradientDrawable cb = new GradientDrawable();
        cb.setCornerRadius(dp(activity, 24f));
        cb.setColor(0);
        cb.setStroke(Math.max(1, dp(activity, 1f)), dark ? 0x33FFFFFF : 0x1F000000);
        cancel.setBackground(cb);
        cancel.setOnClickListener(v -> {
            saveDraft(activity, name.getText().toString());
            dialog.dismiss();
        });
        OxMotion.press(cancel);
        LinearLayout.LayoutParams cLp = new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
        cLp.rightMargin = dp(activity, 12f);
        actions.addView(cancel, cLp);

        TextView create = text(activity, "创建", 15, true, OxMaterial.legibleOn(accent));
        create.setGravity(Gravity.CENTER);
        create.setMinHeight(dp(activity, 48f));
        create.setClickable(true);
        create.setFocusable(true);
        create.setContentDescription("创建 Agent");
        GradientDrawable pb = new GradientDrawable();
        pb.setCornerRadius(dp(activity, 24f));
        pb.setColor(accent);
        create.setBackground(pb);
        create.setOnClickListener(v -> {
            String trimmed = name.getText().toString().trim();
            if (trimmed.isEmpty()) {
                OxDialog.toast(activity, "先输入名字");
                return;
            }
            OxAgent created = new OxAgent();
            created.id = "agent_" + java.util.UUID.randomUUID();
            created.name = trimmed;
            created.providerId = OxMode.getGlobalProviderId();
            if (!OxAgentStore.saveAgent(created)) {
                OxDialog.toast(activity, "创建失败，请重试");
                return;
            }
            clearDraft(activity);
            dialog.dismiss();
            onCreated.onCreated(created);
        });
        OxMotion.press(create);
        actions.addView(create, new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        panel.addView(actions, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        if (OxMaterial.enabled()) {
            OxPopupSurface.apply(panel, activity.getWindow().getDecorView(), 30, dark);
        }

        int width = Math.min(activity.getResources().getDisplayMetrics().widthPixels - dp(activity, 24f),
                dp(activity, 560f));
        int screenH = activity.getResources().getDisplayMetrics().heightPixels;
        final int peekH = Math.max(dp(activity, 260f), (int) (screenH * PEEK_FRACTION));
        final int expandedH = (int) (screenH * EXPANDED_FRACTION);
        FrameLayout.LayoutParams pLp = new FrameLayout.LayoutParams(width, peekH);
        pLp.gravity = Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL;
        viewport.addView(panel, pLp);
        dialog.setContentView(viewport);

        Window w = dialog.getWindow();
        if (w != null) {
            w.setBackgroundDrawableResource(android.R.color.transparent);
            w.setGravity(Gravity.BOTTOM);
            w.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
            WindowManager.LayoutParams lp = w.getAttributes();
            lp.width = width;
            lp.dimAmount = 0.5f;
            w.setAttributes(lp);
            w.addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
        }
        dialog.setCanceledOnTouchOutside(true);
        dialog.setOnCancelListener(d -> saveDraft(activity, name.getText().toString()));

        // 高度直接定好，不依赖 attach 之后的 post（否则回调没跑就等于没绑拖拽）。
        bindDrag(activity, panel, dialog, grabArea, peekH, expandedH);

        String draft = loadDraft(activity);
        if (!draft.isEmpty()) {
            name.setText(draft);
            name.setSelection(draft.length());
        }

        dialog.show();
        if (w != null) w.setLayout(width, WindowManager.LayoutParams.MATCH_PARENT);
        name.requestFocus();
        // 输入法要在窗口拿到焦点之后再请求，否则第一次打开不弹键盘。
        name.postDelayed(() -> {
            name.requestFocus();
            android.view.inputmethod.InputMethodManager imm =
                    (android.view.inputmethod.InputMethodManager)
                            activity.getSystemService(Activity.INPUT_METHOD_SERVICE);
            if (imm != null) {
                imm.showSoftInput(name, android.view.inputmethod.InputMethodManager.SHOW_IMPLICIT);
            }
        }, 180);
        OxMotion.sheetIn(panel);
    }

    /** 抓手下上拖拽：只在抓手上开始，松手吸附到 peek/expanded，超阈值关闭。 */
    @Nullable private static EditText field;

    private static void bindDrag(@NonNull Activity activity, @NonNull final LinearLayout panel,
                                 @NonNull final Dialog dialog, @NonNull View grabArea,
                                 final int peek, final int expanded) {
        final float[] startY = {0};
        final int[] startH = {0};
        grabArea.setOnTouchListener((v, event) -> {
            switch (event.getActionMasked()) {
                case MotionEvent.ACTION_DOWN:
                    startY[0] = event.getRawY();
                    startH[0] = panel.getLayoutParams().height;
                    return true;
                case MotionEvent.ACTION_MOVE: {
                    int delta = (int) (startY[0] - event.getRawY());
                    int next = Math.max(dp(activity, 120f),
                            Math.min(expanded, startH[0] + delta));
                    panel.getLayoutParams().height = next;
                    panel.requestLayout();
                    return true;
                }
                case MotionEvent.ACTION_UP:
                case MotionEvent.ACTION_CANCEL: {
                    int h = panel.getLayoutParams().height;
                    if (h < peek / 2) {
                        // 拖拽关闭也要保留已输入的名字——下次打开还能接着写。
                        if (field != null) saveDraft(activity, field.getText().toString());
                        dialog.dismiss();
                        return true;
                    }
                    int target = h > (peek + expanded) / 2 ? expanded : peek;
                    android.animation.ValueAnimator anim =
                            android.animation.ValueAnimator.ofInt(h, target);
                    anim.setDuration(180);
                    anim.addUpdateListener(a -> {
                        panel.getLayoutParams().height = (int) a.getAnimatedValue();
                        panel.requestLayout();
                    });
                    anim.start();
                    return true;
                }
                default:
                    return true;
            }
        });
    }

    @NonNull
    private static TextView text(@NonNull Activity activity, String value, int size,
                                 boolean medium, int color) {
        TextView view = new TextView(activity);
        view.setText(value);
        view.setTextSize(TypedValue.COMPLEX_UNIT_SP, size);
        view.setTypeface(medium ? OxFonts.medium(activity) : OxFonts.regular(activity));
        view.setIncludeFontPadding(false);
        view.setTextColor(color);
        return view;
    }

    private static void saveDraft(@NonNull Activity activity, @Nullable String name) {
        try {
            activity.getSharedPreferences(PREFS, Activity.MODE_PRIVATE)
                    .edit().putString(KEY_DRAFT, name == null ? "" : name).apply();
        } catch (Throwable ignored) {
            // 草稿只是便利，写不进去不影响创建。
        }
    }

    @NonNull
    private static String loadDraft(@NonNull Activity activity) {
        try {
            String v = activity.getSharedPreferences(PREFS, Activity.MODE_PRIVATE)
                    .getString(KEY_DRAFT, "");
            return v == null ? "" : v;
        } catch (Throwable t) {
            return "";
        }
    }

    private static void clearDraft(@NonNull Activity activity) {
        saveDraft(activity, "");
    }

    private static int dp(@NonNull Activity activity, float value) {
        return Math.round(value * activity.getResources().getDisplayMetrics().density);
    }
}
