package org.telegram.ox.ui.home;

import android.content.Intent;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.text.Editable;
import android.text.TextWatcher;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.inputmethod.InputMethodManager;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.shell.OxAction;
import org.telegram.ox.ui.shell.OxInsets;
import org.telegram.ox.ui.shell.OxMaterial;
import org.telegram.ox.ui.shell.OxMaterialActivity;
import org.telegram.ox.ui.shell.OxMaterialScene;
import org.telegram.ox.ui.skin.SkinEngine;

import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;

/**
 * M3.4：首页搜索与过滤。
 *
 * <p>结果按「列表」呈现，不塞回首页卡片网格；只读检索生活模块的标题与正文，
 * 不改任何记录，也不伪造「最近搜索」之类的历史。
 */
public final class OxHomeSearchActivity extends OxMaterialActivity {

    private OxMaterialScene scene;
    private EditText input;
    private LinearLayout chips;
    private LinearLayout results;
    private TextView status;

    /** 当前选中模块；空集合表示「全部」。 */
    private final Set<String> filter = new LinkedHashSet<>();

    @Override protected void onCreate(@Nullable Bundle state) {
        super.onCreate(state);
        scene = new OxMaterialScene(this, "home");
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.addView(header(), new LinearLayout.LayoutParams(-1, dp(56)));
        root.addView(searchBox(), new LinearLayout.LayoutParams(-1, -2));
        root.addView(chipRow(), new LinearLayout.LayoutParams(-1, -2));

        ScrollView scroll = new ScrollView(this);
        scroll.setVerticalScrollBarEnabled(false);
        scroll.setClipToPadding(false);
        results = new LinearLayout(this);
        results.setOrientation(LinearLayout.VERTICAL);
        results.setPadding(dp(20), dp(8), dp(20), dp(28));
        scroll.addView(results, new ScrollView.LayoutParams(-1, -2));
        root.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1));

        scene.addView(root, new FrameLayout.LayoutParams(-1, -1));
        setContentView(scene);
        OxInsets.edgeToEdge(this);
        OxInsets.applyBoth(scene);
        render();
        OxMotion.fadeSlideInX(root, OxMotion.PAGE_ENTER_DX);
        input.requestFocus();
        input.post(() -> {
            InputMethodManager imm = (InputMethodManager) getSystemService(INPUT_METHOD_SERVICE);
            if (imm != null) imm.showSoftInput(input, InputMethodManager.SHOW_IMPLICIT);
        });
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
        TextView title = text("搜索", 18, true);
        title.setGravity(Gravity.CENTER);
        header.addView(title, new LinearLayout.LayoutParams(0, -2, 1));
        header.addView(new View(this), new LinearLayout.LayoutParams(dp(44), dp(44)));
        return header;
    }

    private View searchBox() {
        boolean dark = SkinEngine.isDark();
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.HORIZONTAL);
        box.setGravity(Gravity.CENTER_VERTICAL);
        box.setPadding(dp(12), 0, dp(12), 0);
        box.setMinimumHeight(dp(44));
        GradientDrawable bg = new GradientDrawable();
        bg.setCornerRadius(dp(22));
        int surface = OxMaterial.enabled()
                ? (dark ? 0xFF1B1E21 : 0xFFFFFFFF)
                : SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null)
                        .color("surface", dark ? 0xFF292C30 : 0xFFFFFFFF);
        bg.setColor(surface);
        box.setBackground(bg);

        ImageView icon = new ImageView(this);
        icon.setImageDrawable(new OxIconDrawable(OxIcons.get("search")));
        icon.setColorFilter(OxMaterial.muted(dark));
        box.addView(icon, new LinearLayout.LayoutParams(dp(18), dp(18)));

        input = new EditText(this);
        input.setHint("搜索待办、便签、日记…");
        input.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        input.setSingleLine(true);
        input.setBackground(null);
        input.setIncludeFontPadding(false);
        input.setTextColor(OxMaterial.foreground(dark));
        input.setHintTextColor(OxMaterial.muted(dark));
        input.setPadding(dp(10), dp(10), dp(8), dp(10));
        input.setImeOptions(android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH);
        input.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int a, int b, int c) { }
            @Override public void onTextChanged(CharSequence s, int a, int b, int c) { render(); }
            @Override public void afterTextChanged(Editable s) { }
        });
        box.addView(input, new LinearLayout.LayoutParams(0, -2, 1f));

        ImageView clear = new ImageView(this);
        clear.setContentDescription("清空");
        clear.setImageDrawable(new OxIconDrawable(OxIcons.get("close")));
        clear.setColorFilter(OxMaterial.muted(dark));
        clear.setPadding(dp(4), dp(4), dp(4), dp(4));
        clear.setVisibility(View.GONE);
        clear.setOnClickListener(v -> {
            input.setText("");
            input.requestFocus();
        });
        input.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int a, int b, int c) { }
            @Override public void onTextChanged(CharSequence s, int a, int b, int c) {
                clear.setVisibility(s.length() == 0 ? View.GONE : View.VISIBLE);
            }
            @Override public void afterTextChanged(Editable s) { }
        });
        box.addView(clear, new LinearLayout.LayoutParams(dp(26), dp(26)));

        // 外层留白用 padding 实现：输入框自身的内边距用来放图标与光标。
        FrameLayout wrap = new FrameLayout(this);
        wrap.setPadding(dp(20), dp(8), dp(20), dp(8));
        wrap.addView(box, new FrameLayout.LayoutParams(-1, -2));
        return wrap;
    }

    private View chipRow() {
        HorizontalScrollView scroll = new HorizontalScrollView(this);
        scroll.setHorizontalScrollBarEnabled(false);
        scroll.setClipToPadding(false);
        chips = new LinearLayout(this);
        chips.setOrientation(LinearLayout.HORIZONTAL);
        chips.setPadding(dp(20), dp(4), dp(20), dp(6));
        scroll.addView(chips, new HorizontalScrollView.LayoutParams(-2, -2));
        rebuildChips();
        return scroll;
    }

    private void rebuildChips() {
        chips.removeAllViews();
        boolean dark = SkinEngine.isDark();
        addChip("全部", filter.isEmpty(), () -> {
            filter.clear();
            rebuildChips();
            render();
        });
        for (String kind : OxHomeData.SEARCH_KINDS) {
            final String k = kind;
            addChip(OxHomeData.kindLabel(kind), filter.contains(kind), () -> {
                if (filter.contains(k)) filter.remove(k);
                else filter.add(k);
                rebuildChips();
                render();
            });
        }
        chips.setTag(dark ? "dark" : "light");
    }

    private void addChip(String label, boolean selected, Runnable onClick) {
        boolean dark = SkinEngine.isDark();
        int accent = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null)
                .color("accent", dark ? 0xFFC8EF6A : 0xFF4D6D2E);
        TextView chip = text(label, 13, selected);
        chip.setGravity(Gravity.CENTER);
        chip.setPadding(dp(14), dp(7), dp(14), dp(7));
        chip.setClickable(true);
        chip.setFocusable(true);
        chip.setContentDescription(label + (selected ? "，已选中" : ""));
        GradientDrawable bg = new GradientDrawable();
        bg.setCornerRadius(dp(16));
        if (selected) {
            bg.setColor(accent);
            chip.setTextColor(OxMaterial.legibleOn(accent));
        } else {
            bg.setColor(0);
            bg.setStroke(dp(1), dark ? 0x33FFFFFF : 0x1F000000);
            chip.setTextColor(OxMaterial.muted(dark));
        }
        chip.setBackground(bg);
        chip.setOnClickListener(v -> onClick.run());
        OxMotion.press(chip, OxMotion.PRESS_SCALE_SMALL);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, -2);
        lp.rightMargin = dp(8);
        chips.addView(chip, lp);
    }

    private void render() {
        if (results == null) return;
        results.removeAllViews();
        boolean dark = SkinEngine.isDark();
        String query = input == null ? "" : input.getText().toString();
        if (query.trim().isEmpty()) {
            results.addView(emptyState("输入关键词后开始搜索", "范围：待办、便签、日记、信件、纪念日、这周", dark));
            return;
        }
        List<OxHomeData.Hit> hits = OxHomeData.search(this, query, filter);
        if (hits.isEmpty()) {
            results.addView(emptyState("没有匹配的内容", "换个关键词，或把筛选切回「全部」", dark));
            return;
        }
        status = text("找到 " + hits.size() + " 条", 12, false);
        status.setTextColor(OxMaterial.muted(dark));
        status.setPadding(dp(4), dp(6), dp(4), dp(10));
        results.addView(status);
        for (OxHomeData.Hit hit : hits) results.addView(resultRow(hit, dark));
    }

    private View emptyState(String title, String hint, boolean dark) {
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setGravity(Gravity.CENTER);
        box.setPadding(0, dp(56), 0, dp(24));
        TextView t = text(title, 16, true);
        t.setGravity(Gravity.CENTER);
        t.setTextColor(OxMaterial.foreground(dark));
        box.addView(t);
        TextView h = text(hint, 12, false);
        h.setGravity(Gravity.CENTER);
        h.setTextColor(OxMaterial.muted(dark));
        h.setPadding(0, dp(8), 0, 0);
        box.addView(h);
        return box;
    }

    private View resultRow(@NonNull final OxHomeData.Hit hit, boolean dark) {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.VERTICAL);
        row.setPadding(dp(14), dp(12), dp(14), dp(12));
        row.setClickable(true);
        row.setFocusable(true);
        row.setMinimumHeight(dp(56));
        GradientDrawable bg = new GradientDrawable();
        bg.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_CARD));
        bg.setColor(OxMaterial.enabled()
                ? OxMaterial.surface(dark)
                : SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null)
                        .color("surface", dark ? 0xFF292C30 : 0xFFFFFFFF));
        row.setBackground(bg);
        row.setContentDescription(hit.label + "：" + (hit.title.isEmpty() ? hit.body : hit.title));

        LinearLayout meta = new LinearLayout(this);
        meta.setOrientation(LinearLayout.HORIZONTAL);
        meta.setGravity(Gravity.CENTER_VERTICAL);
        TextView label = text(hit.label, 11, true);
        label.setTextColor(OxMaterial.muted(dark));
        meta.addView(label);
        if (hit.done) {
            TextView done = text("已完成", 11, false);
            done.setTextColor(OxMaterial.muted(dark));
            LinearLayout.LayoutParams dlp = new LinearLayout.LayoutParams(-2, -2);
            dlp.leftMargin = dp(8);
            meta.addView(done, dlp);
        }
        row.addView(meta);

        TextView title = text(hit.title.isEmpty() ? "（无标题）" : hit.title, 15, true);
        title.setTextColor(OxMaterial.foreground(dark));
        title.setTypeface(OxFonts.medium(this), Typeface.BOLD);
        title.setSingleLine(true);
        title.setEllipsize(android.text.TextUtils.TruncateAt.END);
        title.setPadding(0, dp(6), 0, 0);
        row.addView(title);

        if (!hit.body.isEmpty() && !hit.body.equals(hit.title)) {
            TextView body = text(hit.body, 13, false);
            body.setTextColor(OxMaterial.muted(dark));
            body.setMaxLines(2);
            body.setEllipsize(android.text.TextUtils.TruncateAt.END);
            body.setPadding(0, dp(4), 0, 0);
            row.addView(body);
        }
        row.setOnClickListener(v -> {
            startActivity(new Intent(this, org.telegram.ox.ui.common.OxListCardActivity.class)
                    .putExtra(org.telegram.ox.ui.common.OxListCardActivity.EXTRA_KIND, hit.kind));
        });
        OxMotion.press(row);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.bottomMargin = dp(8);
        row.setLayoutParams(lp);
        return row;
    }

    @NonNull
    private TextView text(String value, int size, boolean medium) {
        TextView view = new TextView(this);
        view.setText(value);
        view.setTextSize(TypedValue.COMPLEX_UNIT_SP, size);
        view.setTypeface(medium ? OxFonts.medium(this) : OxFonts.regular(this),
                medium ? Typeface.BOLD : Typeface.NORMAL);
        view.setIncludeFontPadding(false);
        return view;
    }

    private int dp(float value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }
}
