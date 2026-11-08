package org.telegram.ox.ui.component.gallery;

import android.content.Context;
import android.graphics.Color;
import android.graphics.Typeface;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.component.OxBadge;
import org.telegram.ox.ui.component.OxBubble;
import org.telegram.ox.ui.component.OxButton;
import org.telegram.ox.ui.component.OxCard;
import org.telegram.ox.ui.component.OxColorPicker;
import org.telegram.ox.ui.component.OxChip;
import org.telegram.ox.ui.component.OxComponent;
import org.telegram.ox.ui.component.OxInput;
import org.telegram.ox.ui.component.OxListItem;
import org.telegram.ox.ui.component.OxSectionHeader;
import org.telegram.ox.ui.component.OxSlider;
import org.telegram.ox.ui.component.OxSwitch;
import org.telegram.ox.ui.skin.SkinEngine;

import java.util.ArrayList;
import java.util.List;

/**
 * 组件画廊：每个组件 × 每个状态 × 当前调色板。
 *
 * <p>G2 验收要求「组件画廊，每个组件 × 每个状态 × 18 套调色板的截图」。
 * 这个类负责把组件按状态摆出来，配色由 {@link SkinEngine} 当前文档决定，
 * 换调色板只需换文档再重建。
 *
 * <p>debug 入口：{@code OxGalleryActivity}。
 */
public final class ComponentGallery {

    /** 状态列表，和 {@link SkinEngine} 的状态位对应。 */
    private static final int[] STATES = {
            SkinEngine.STATE_DEFAULT,
            SkinEngine.STATE_PRESSED,
            SkinEngine.STATE_DISABLED,
            SkinEngine.STATE_FOCUSED,
            SkinEngine.STATE_SELECTED,
    };

    private static final String[] STATE_NAMES = {
            "默认", "按下", "禁用", "聚焦", "选中",
    };

    private ComponentGallery() {
    }

    /** 构建整个画廊。 */
    @NonNull
    public static View build(@NonNull Context context) {
        ScrollView scroll = new ScrollView(context);
        LinearLayout root = new LinearLayout(context);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(context, 16), dp(context, 16), dp(context, 16), dp(context, 32));
        scroll.addView(root, new ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 顶部信息
        root.addView(infoBar(context));

        // 逐组
        addButtonGroup(context, root);
        addBubbleGroup(context, root);
        addInputGroup(context, root);
        addListItemGroup(context, root);
        addControlGroup(context, root);
        addContainerGroup(context, root);

        return scroll;
    }

    // ---------- 各组 ----------

    private static void addButtonGroup(@NonNull Context context, @NonNull LinearLayout root) {
        section(context, root, "按钮");

        for (String id : new String[]{
                OxButton.ID_PRIMARY, OxButton.ID_SECONDARY,
                OxButton.ID_TEXT, OxButton.ID_ICON}) {
            row(context, root, id);
            LinearLayout line = new LinearLayout(context);
            line.setOrientation(LinearLayout.HORIZONTAL);
            for (int i = 0; i < STATES.length; i++) {
                OxButton b = new OxButton(context, id);
                b.setText(id.endsWith("icon") ? "★" : STATE_NAMES[i]);
                b.setState(STATES[i]);
                LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
                lp.rightMargin = dp(context, 8);
                line.addView(b.view(), lp);
            }
            root.addView(line);
        }
    }

    private static void addBubbleGroup(@NonNull Context context, @NonNull LinearLayout root) {
        section(context, root, "消息气泡");

        for (String id : new String[]{
                OxBubble.ID_OUT, OxBubble.ID_IN, OxBubble.ID_SYSTEM,
                OxBubble.ID_TOOL, OxBubble.ID_WORKING}) {
            row(context, root, id);
            OxBubble b = new OxBubble(context, id);
            b.setText(sampleText(id));
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            lp.bottomMargin = dp(context, 8);
            root.addView(b.view(), lp);
        }
    }

    private static void addInputGroup(@NonNull Context context, @NonNull LinearLayout root) {
        section(context, root, "输入");
        row(context, root, OxInput.ID);

        OxInput input = new OxInput(context);
        input.setHint("输入框 hint");
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.bottomMargin = dp(context, 8);
        root.addView(input.view(), lp);
    }

    private static void addListItemGroup(@NonNull Context context, @NonNull LinearLayout root) {
        section(context, root, "列表");

        row(context, root, OxListItem.ID + "（带副标题）");
        OxListItem item = new OxListItem(context);
        item.setTitle("列表项标题");
        item.setSubtitle("副标题说明文字");
        root.addView(item.view(), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        row(context, root, OxListItem.ID + "（无副标题）");
        OxListItem plain = new OxListItem(context);
        plain.setTitle("只有标题");
        root.addView(plain.view(), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        row(context, root, OxSectionHeader.ID);
        OxSectionHeader header = new OxSectionHeader(context);
        header.setText("分组标题");
        root.addView(header.view(), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    }

    private static void addControlGroup(@NonNull Context context, @NonNull LinearLayout root) {
        section(context, root, "控件");

        // 开关
        row(context, root, OxSwitch.ID);
        LinearLayout switchLine = new LinearLayout(context);
        switchLine.setOrientation(LinearLayout.HORIZONTAL);
        for (boolean checked : new boolean[]{false, true}) {
            OxSwitch sw = new OxSwitch(context);
            sw.setChecked(checked);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            lp.rightMargin = dp(context, 16);
            switchLine.addView(sw.view(), lp);
        }
        root.addView(switchLine);

        // 标签
        row(context, root, OxChip.ID);
        LinearLayout chipLine = new LinearLayout(context);
        chipLine.setOrientation(LinearLayout.HORIZONTAL);
        for (String t : new String[]{"标签一", "标签二", "标签三"}) {
            OxChip chip = new OxChip(context);
            chip.setText(t);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            lp.rightMargin = dp(context, 8);
            chipLine.addView(chip.view(), lp);
        }
        root.addView(chipLine);

        // 徽章
        row(context, root, OxBadge.ID);
        LinearLayout badgeLine = new LinearLayout(context);
        badgeLine.setOrientation(LinearLayout.HORIZONTAL);
        for (String t : new String[]{"3", "99+", "NEW"}) {
            OxBadge badge = new OxBadge(context);
            badge.setText(t);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            lp.rightMargin = dp(context, 8);
            badgeLine.addView(badge.view(), lp);
        }
        root.addView(badgeLine);

        // 取色器：12 个预设色 + 当前色 HEX + WCAG 对比度。
        //
        // OxColorPicker 是 P5 就写好的组件（179 行），一直零引用 ——
        // 微调页自己画了一套简化色板，没有用它。放进画廊先让它可见可点，
        // 顺带验证对比度提示在每套皮肤下都正常。
        row(context, root, OxColorPicker.ID);
        OxColorPicker picker = new OxColorPicker(context);
        picker.setAgainst(0xFFF6F2E9);
        picker.setOnPick(c -> { /* 画廊里只演示，不落盘 */ });
        LinearLayout.LayoutParams pickerLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        pickerLp.bottomMargin = dp(context, 16);
        root.addView(picker.view(), pickerLp);

        // 滑块：轨道 4dp / 滑块 20dp / 带数值。
        row(context, root, OxSlider.ID);
        OxSlider slider = new OxSlider(context);
        slider.setLabel("背景强度");
        slider.setRange(0f, 100f, 5f);
        slider.setValue(60f);
        slider.setOnChange(v -> { /* 画廊里只演示 */ });
        root.addView(slider.view(), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 组件自省：把当前页所有带 ox_component tag 的 View 导成 JSON。
        //
        // ComponentInspector 是 C3「点哪改哪」与 DIY 覆盖率统计的底层，
        // 之前没有任何 UI 入口。这里给个按钮，点一下把结果弹出来。
        row(context, root, "componentInspector");
        org.telegram.ox.ui.component.OxButton inspect =
                new org.telegram.ox.ui.component.OxButton(context,
                        org.telegram.ox.ui.component.OxButton.ID_SECONDARY);
        inspect.setText("导出自省 JSON");
        inspect.view().setOnClickListener(v ->
                org.telegram.ox.ui.component.gallery.ComponentInspectorDialog.show(
                        context, root));
        root.addView(inspect.view(), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    }

    private static void addContainerGroup(@NonNull Context context, @NonNull LinearLayout root) {
        section(context, root, "容器");
        row(context, root, OxCard.ID);

        OxCard card = new OxCard(context);
        TextView tv = new TextView(context);
        tv.setText("卡片内容");
        card.container().addView(tv);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.bottomMargin = dp(context, 8);
        root.addView(card.view(), lp);
    }

    // ---------- 辅助 ----------

    @NonNull
    private static View infoBar(@NonNull Context context) {
        LinearLayout bar = new LinearLayout(context);
        bar.setOrientation(LinearLayout.VERTICAL);
        bar.setPadding(0, 0, 0, dp(context, 16));

        org.telegram.ox.ui.skin.ResolvedStyle page =
                SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int textColor = page.color("foreground", 0xFF000000);
        int secondary = page.color("secondary", 0xFF888888);

        TextView title = new TextView(context);
        title.setText("OxUI 组件画廊");
        title.setTextSize(24);
        title.setTypeface(Typeface.DEFAULT_BOLD);
        title.setTextColor(textColor);
        bar.addView(title);

        TextView meta = new TextView(context);
        String skinId = "（未加载皮肤）";
        org.telegram.ox.ui.skin.SkinDocument doc = SkinEngine.document();
        if (doc != null) skinId = doc.id() + " / " + doc.name();
        meta.setText("皮肤：" + skinId + "　版本：" + SkinEngine.revision()
                + "　深色：" + (SkinEngine.isDark() ? "是" : "否"));
        meta.setTextSize(12);
        meta.setTextColor(secondary);
        bar.addView(meta);

        return bar;
    }

    private static void section(@NonNull Context context, @NonNull LinearLayout root,
                                @NonNull String title) {
        org.telegram.ox.ui.skin.ResolvedStyle page =
                SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        TextView tv = new TextView(context);
        tv.setText(title);
        tv.setTextSize(18);
        tv.setTypeface(Typeface.DEFAULT_BOLD);
        tv.setTextColor(page.color("foreground", 0xFF000000));
        tv.setPadding(0, dp(context, 24), 0, dp(context, 8));
        root.addView(tv);
    }

    private static void row(@NonNull Context context, @NonNull LinearLayout root,
                            @NonNull String label) {
        org.telegram.ox.ui.skin.ResolvedStyle page =
                SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        TextView tv = new TextView(context);
        tv.setText(label);
        tv.setTextSize(11);
        tv.setTextColor(page.color("secondary", 0xFF999999));
        tv.setPadding(0, dp(context, 8), 0, dp(context, 4));
        root.addView(tv);
    }

    @NonNull
    private static String sampleText(@NonNull String bubbleId) {
        if (OxBubble.ID_SYSTEM.equals(bubbleId)) return "系统消息：会话已创建";
        if (OxBubble.ID_TOOL.equals(bubbleId)) return "✓ tool_calling 1.2s · 4.8 KB";
        if (OxBubble.ID_WORKING.equals(bubbleId)) return "正在思考…";
        if (OxBubble.ID_OUT.equals(bubbleId)) return "这是用户发出的消息，用来检查气泡的宽度、圆角和文字颜色。";
        return "这是 Agent 回复的消息，用来检查入向气泡的样式是否和出向区分得开。";
    }

    private static int dp(@NonNull Context context, float value) {
        return Math.round(android.util.TypedValue.applyDimension(
                android.util.TypedValue.COMPLEX_UNIT_DIP, value,
                context.getResources().getDisplayMetrics()));
    }
}
