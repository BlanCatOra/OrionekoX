package org.telegram.ox.ui.skineditor;

import android.content.Context;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.text.Editable;
import android.text.TextWatcher;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.component.OxDialog;

public final class OxElementInspectorView extends LinearLayout {

    /** 改动回调。 */
    public interface OnChange {
        /**
         * 某个属性改了。
         *
         * @param props 改后的完整快照
         * @param field 哪个字段（"text" / "textSizeSp" / ...）
         */
        void onChanged(@NonNull OxElementPicker.Picked.Props props, @NonNull String field);
    }

    @Nullable private OxElementPicker.Picked.Props props;
    @Nullable private OnChange onChange;
    /** 展开状态。默认折叠——只占一行，不挡预览。 */
    private boolean expanded;
    /** 标题基础文字（不含箭头）。 */
    @Nullable private String headerBase;
    @NonNull private final LinearLayout rows;
    @NonNull private final TextView header;

    public OxElementInspectorView(@NonNull Context context) {
        super(context);
        setOrientation(VERTICAL);

        // 2026-11-12：面板可折叠。
        //
        // 真机实测发现：面板展开时盖住了预览卡，用户看不到改动效果。
        // 标题行点击折叠/展开，默认折叠——只占一行高度。
        header = new TextView(context);
        header.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
        header.setTextColor(0xFF9A9CA5);
        header.setIncludeFontPadding(false);
        header.setPadding(dp(16), dp(12), dp(16), dp(12));
        header.setClickable(true);
        header.setFocusable(true);
        GradientDrawable hbg = new GradientDrawable();
        hbg.setShape(GradientDrawable.RECTANGLE);
        hbg.setCornerRadii(new float[]{dp(14), dp(14), dp(14), dp(14), 0, 0, 0, 0});
        hbg.setColor(0xFF171A1F);
        header.setBackground(hbg);
        header.setOnClickListener(v -> setExpanded(!expanded));
        addView(header);

        rows = new LinearLayout(context);
        rows.setOrientation(VERTICAL);
        GradientDrawable rbg = new GradientDrawable();
        rbg.setShape(GradientDrawable.RECTANGLE);
        rbg.setColor(0xFF171A1F);
        rows.setBackground(rbg);
        addView(rows, new LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    }

    /**
     * 展开 / 折叠面板。
     *
     * <p>折叠时只显示标题行（一行高度），展开时显示全部属性行。
     */
    public void setExpanded(boolean on) {
        expanded = on;
        rows.setVisibility(on ? VISIBLE : GONE);
        updateHeaderText();
    }

    /** 展开着吗。 */
    public boolean isExpanded() {
        return expanded;
    }

    /** 更新标题文字（带折叠箭头）。 */
    private void updateHeaderText() {
        String base = headerBase == null ? "\u672a\u9009\u4e2d\u5143\u7d20" : headerBase;
        header.setText((expanded ? "\u25be " : "\u25b8 ") + base);
    }


    /** 设改动回调。 */
    public void setOnChange(@Nullable OnChange cb) {
        onChange = cb;
    }

    /**
     * 绑定一个选中元素，重建面板。
     *
     * @param picked 选中结果；null 表示清空
     */
    public void bind(@Nullable OxElementPicker.Picked picked) {
        rows.removeAllViews();
        if (picked == null) {
            props = null;
            headerBase = "未选中元素";
            updateHeaderText();
            return;
        }
        props = picked.props;
        headerBase = picked.describe();
        updateHeaderText();
        // 2026-11-12：默认展开条件。
        //
        // 原来一律折叠，真机实测发现：选中首页根容器后，用户看不到
        // 「布局」这一行——因为折叠时 rows 是 GONE，而 OxTuneView 自己的
        // 「已选中」行也在屏幕上，两者混在一起，用户以为面板没出来。
        //
        // 现在：首页根容器默认展开（它的可改项少，展开不占多少高度）；
        // 其他元素仍默认折叠（可改项多，展开会挡预览）。
        setExpanded(picked.isHomeRoot());

        // ── 文字内容 ──
        if (props.hasText()) {
            addTextRow("文字", props.text, v -> {
                if (props == null) return;
                props.text = v;
                notifyChange("text");
            });
        }

        // ── 字号 ──
        if (props.hasText()) {
            addNumberRow("字号", "sp", props.textSizeSp, 8, 48, 1, v -> {
                if (props == null) return;
                props.textSizeSp = v;
                notifyChange("textSizeSp");
            });
        }

        // ── 文字色 ──
        if (props.hasText()) {
            addColorRow("文字色", props.textColor, c -> {
                if (props == null) return;
                props.textColor = c;
                notifyChange("textColor");
            });
        }

        // ── 布局模式（2026-11-12）──
        //
        // 可以调整为我之前说过的非瀑布流首页」。
        //
        // 只有选中首页根容器（OxHomeView / OxCardGrid）时才显示这行——
        // 别的元素没有「布局」这个概念。
        if (picked.isHomeRoot()) {
            addLayoutRow();
        }

        // ── 背景色 ──
        addColorRow("背景色", props.backgroundColor, c -> {
            if (props == null) return;
            props.backgroundColor = c;
            notifyChange("backgroundColor");
        });

        // ── 圆角 ──
        if (props.hasCorner()) {
            addNumberRow("圆角", "px", props.cornerRadius, 0, 64, 1, v -> {
                if (props == null) return;
                props.cornerRadius = Math.round(v);
                notifyChange("cornerRadius");
            });
        }

        // ── 粗体 ──
        if (props.hasText()) {
            addToggleRow("粗体", props.bold, v -> {
                if (props == null) return;
                props.bold = v;
                notifyChange("bold");
            });
        }

        // ── 可见性 ──
        addToggleRow("可见", props.visible, v -> {
            if (props == null) return;
            props.visible = v;
            notifyChange("visible");
        });
    }

    /** 当前快照（可能为 null）。 */
    @Nullable
    public OxElementPicker.Picked.Props props() {
        return props;
    }

    private void notifyChange(@NonNull String field) {
        if (onChange != null && props != null) onChange.onChanged(props, field);
    }

    // ── 行构建 ──

    /**
     * 布局模式行（2026-11-12）。
     *
     * <p>只对首页根容器显示。三档：瀑布流 / 列表 / 紧凑。
     */
    private void addLayoutRow() {
        LinearLayout row = rowShell("\u5e03\u5c40");
        TextView val = new TextView(getContext());
        val.setText(homeLayoutLabel());
        val.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        val.setTextColor(0xFF7BD88F);
        val.setIncludeFontPadding(false);
        val.setGravity(Gravity.END);
        row.addView(val, new LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        row.setOnClickListener(v -> {
            String[] labels = {"\u7011\u5e03\u6d41", "\u5217\u8868", "\u7d27\u51d1"};
            String[] keys = {"waterfall", "list", "compact"};
            android.app.Activity act = activity();
            if (act == null) return;
            OxDialog.list(act, labels, i -> {
                org.telegram.ox.OxMode.setHomeLayout(keys[i]);
                val.setText(labels[i]);
                if (props != null) notifyChange("homeLayout");
            });
        });
        rows.addView(row);
    }

    /** 当前布局模式的中文名。 */
    @NonNull
    private String homeLayoutLabel() {
        String m = org.telegram.ox.OxMode.getHomeLayout();
        if ("list".equals(m)) return "\u5217\u8868";
        if ("compact".equals(m)) return "\u7d27\u51d1";
        return "\u7011\u5e03\u6d41";
    }


    private void addTextRow(@NonNull String label, @NonNull String value,
                            @NonNull OnValue<String> onSet) {
        LinearLayout row = rowShell(label);
        EditText et = new EditText(getContext());
        et.setText(value);
        et.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        et.setTextColor(0xFFF2F4F7);
        et.setIncludeFontPadding(false);
        et.setBackground(null);
        et.setPadding(0, dp(4), 0, dp(4));
        et.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int a, int b, int c) { }
            @Override public void onTextChanged(CharSequence s, int a, int b, int c) { }
            @Override public void afterTextChanged(Editable s) {
                onSet.set(s == null ? "" : s.toString());
            }
        });
        row.addView(et, new LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        rows.addView(row);
    }

    private void addNumberRow(@NonNull String label, @NonNull String unit,
                              float value, float min, float max, float step,
                              @NonNull OnValue<Float> onSet) {
        LinearLayout row = rowShell(label);
        TextView val = new TextView(getContext());
        val.setText(fmt(value) + " " + unit);
        val.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        val.setTextColor(0xFF7BD88F);
        val.setIncludeFontPadding(false);
        val.setGravity(Gravity.END);
        row.addView(val, new LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // 减 / 加
        TextView minus = stepBtn("−");
        minus.setOnClickListener(v -> {
            float nv = Math.max(min, value - step);
            val.setText(fmt(nv) + " " + unit);
            onSet.set(nv);
        });
        row.addView(minus);
        TextView plus = stepBtn("+");
        plus.setOnClickListener(v -> {
            float nv = Math.min(max, value + step);
            val.setText(fmt(nv) + " " + unit);
            onSet.set(nv);
        });
        row.addView(plus);
        rows.addView(row);
    }

    private void addColorRow(@NonNull String label, int color,
                             @NonNull OnValue<Integer> onSet) {
        LinearLayout row = rowShell(label);
        // 色块
        View swatch = new View(getContext());
        GradientDrawable g = new GradientDrawable();
        g.setShape(GradientDrawable.RECTANGLE);
        g.setCornerRadius(dp(4));
        g.setColor(color == 0 ? Color.TRANSPARENT : color);
        g.setStroke(dp(1), 0xFF3A3F47);
        swatch.setBackground(g);
        row.addView(swatch, new LayoutParams(dp(22), dp(22)));

        TextView hex = new TextView(getContext());
        hex.setText(color == 0 ? "透明" : String.format("#%08X", color));
        hex.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
        hex.setTextColor(0xFF9A9CA5);
        hex.setIncludeFontPadding(false);
        hex.setPadding(dp(8), 0, 0, 0);
        row.addView(hex, new LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        row.setOnClickListener(v -> pickColor(color, c -> {
            g.setColor(c == 0 ? Color.TRANSPARENT : c);
            swatch.setBackground(g);
            hex.setText(c == 0 ? "透明" : String.format("#%08X", c));
            onSet.set(c);
        }));
        rows.addView(row);
    }

    private void addToggleRow(@NonNull String label, boolean value,
                              @NonNull OnValue<Boolean> onSet) {
        LinearLayout row = rowShell(label);
        TextView state = new TextView(getContext());
        state.setText(value ? "开" : "关");
        state.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        state.setTextColor(value ? 0xFF7BD88F : 0xFF6E7683);
        state.setIncludeFontPadding(false);
        state.setGravity(Gravity.END);
        row.addView(state, new LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        final boolean[] cur = {value};
        row.setOnClickListener(v -> {
            cur[0] = !cur[0];
            state.setText(cur[0] ? "开" : "关");
            state.setTextColor(cur[0] ? 0xFF7BD88F : 0xFF6E7683);
            onSet.set(cur[0]);
        });
        rows.addView(row);
    }

    @NonNull
    private LinearLayout rowShell(@NonNull String label) {
        LinearLayout row = new LinearLayout(getContext());
        row.setOrientation(HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(16), dp(9), dp(16), dp(9));
        row.setClickable(true);

        TextView tv = new TextView(getContext());
        tv.setText(label);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        tv.setTextColor(0xFFA8AFBA);
        tv.setIncludeFontPadding(false);
        row.addView(tv, new LayoutParams(dp(64),
                ViewGroup.LayoutParams.WRAP_CONTENT));
        return row;
    }

    @NonNull
    private TextView stepBtn(@NonNull String label) {
        TextView tv = new TextView(getContext());
        tv.setText(label);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f);
        tv.setTextColor(0xFF7BD88F);
        tv.setGravity(Gravity.CENTER);
        tv.setIncludeFontPadding(false);
        GradientDrawable g = new GradientDrawable();
        g.setShape(GradientDrawable.RECTANGLE);
        g.setCornerRadius(dp(6));
        g.setColor(0xFF1E2228);
        tv.setBackground(g);
        LayoutParams lp = new LayoutParams(dp(30), dp(30));
        lp.leftMargin = dp(6);
        tv.setLayoutParams(lp);
        tv.setClickable(true);
        return tv;
    }

    /**
     * 取色器。
     *
     * <p>用 OxDialog 的列表选预设色 + 「自定义」输入 hex。
     * 不做 HSV 转盘——那个要自绘，成本高且用户多半直接填 hex。
     */
    private void pickColor(int current, @NonNull OnValue<Integer> onSet) {
        String[] presets = {
                "#F2F4F7 白", "#A8AFBA 灰", "#6E7683 暗灰",
                "#7BD88F 绿", "#5AA9E6 蓝", "#E6A85A 橙",
                "#E65A5A 红", "#B87BE6 紫", "#F2E65A 黄",
                "透明",
        };
        int[] values = {
                0xFFF2F4F7, 0xFFA8AFBA, 0xFF6E7683,
                0xFF7BD88F, 0xFF5AA9E6, 0xFFE6A85A,
                0xFFE65A5A, 0xFFB87BE6, 0xFFF2E65A,
                0,
        };
        android.app.Activity act = activity();
        if (act == null) return;
        OxDialog.list(act, presets, i -> {
            if (i == presets.length - 1) {
                // 最后一项是「自定义」
                EditText input = new EditText(act);
                input.setText(String.format("%08X", current));
                OxDialog.editText(act, "自定义颜色",
                        input, "确定", hex -> {
                            try {
                                String h = hex.trim();
                                if (h.startsWith("#")) h = h.substring(1);
                                int c = (int) Long.parseLong(h, 16);
                                if (h.length() <= 6) c |= 0xFF000000;
                                onSet.set(c);
                            } catch (Throwable ignored) {
                                // 解析失败不改
                            }
                        });
            } else {
                onSet.set(values[i]);
            }
        });
    }

    /** 从 Context 里挖出 Activity（OxDialog 要 Activity）。 */
    @Nullable
    private android.app.Activity activity() {
        android.content.Context c = getContext();
        while (c instanceof android.content.ContextWrapper) {
            if (c instanceof android.app.Activity) return (android.app.Activity) c;
            c = ((android.content.ContextWrapper) c).getBaseContext();
        }
        return null;
    }

    private static String fmt(float v) {
        if (v == Math.floor(v)) return String.valueOf((int) v);
        return String.format("%.1f", v);
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }

    /** 值回调。 */
    private interface OnValue<T> {
        void set(T v);
    }
}
