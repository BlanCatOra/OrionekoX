package org.telegram.ox.ui.files;

import org.telegram.ox.ui.component.OxInput;
import android.app.Activity;
import android.graphics.Typeface;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * H-07：设定文件编辑器——底部 sheet，多行编辑。
 *
 * <p><b>问题</b>（H-07 现状）：新建文件后点进去是改名字，输入框是单行一条。
 * 原因是 {@code OxFilesActivity.openEditor} 用的是 {@link OxDialog#prompt}——
 * 那个 API 只有一个单行 {@code EditText}。
 *
 * <p><b>照 H-07 的要求</b>：
 * <ul>
 *   <li>点进去是<b>编辑内容</b>（多行），不是改名字</li>
 *   <li>另外提供<b>改名字</b>的入口</li>
 *   <li>底部 sheet（不是全屏页），高度 85vh，可滚动</li>
 *   <li>字段：文件名（自动加 .md）+ 内容（多行，等宽字体）+ 模板（可选）</li>
 *   <li>底部固定「取消」/「保存」</li>
 *   <li>有改动时返回前弹确认（放弃修改？）</li>
 *   <li>保存后立即刷新列表</li>
 * </ul>
 *
 * <p><b>竞品参考</b>：
 * <ul>
 *   <li>Chatbox Soul 编辑：Save / Reset to template 两个按钮，文本框直接编辑 markdown</li>
 *   <li>Operit Memory Base：New Memory 表单，Cancel / Save</li>
 *   <li>Chatbox Edit Model：底部 sheet，字段竖排，底部 Save</li>
 * </ul>
 */
public final class OxFileEditorSheet {

    private OxFileEditorSheet() {}

    /** 从皮肤取一个颜色。 */
    private static int color(@NonNull String key, int fallback) {
        try {
            org.telegram.ox.ui.skin.ResolvedStyle page = SkinEngine.resolve(
                    "page", null, SkinEngine.STATE_DEFAULT, null);
            return page == null ? fallback : page.color(key, fallback);
        } catch (Throwable ignored) {
            return fallback;
        }
    }

    /** sheet 高度占屏幕比例。H-07 明确：85vh。 */
    public static final float HEIGHT_FRACTION = 0.85f;

    /** 内容框最小高度（dp）。 */
    public static final int CONTENT_MIN_HEIGHT_DP = 240;

    /** 内容框用的等宽字体。 */
    @NonNull
    public static Typeface monoTypeface(@NonNull Activity a) {
        return Typeface.MONOSPACE;
    }

    /** 一次编辑的结果。 */
    public interface OnSave {
        /**
         * @param fileName 最终文件名（已补 .md）
         * @param content  文件内容
         * @param renamed  是否改过名字（原名 ≠ 新名）
         */
        void onSave(@NonNull String fileName, @NonNull String content, boolean renamed);
    }

    /**
     * 打开编辑器。
     *
     * @param activity   宿主
     * @param fileName   当前文件名（新建时传建议名，如 "notes.md"）
     * @param content    当前内容（新建时传模板内容）
     * @param isNew      true = 新建，false = 编辑已有文件
     * @param onSave     保存回调
     */
    public static void open(@NonNull Activity activity,
                            @NonNull String fileName,
                            @NonNull String content,
                            boolean isNew,
                            @NonNull OnSave onSave) {
        
        ScrollView scroll = new ScrollView(activity);
        scroll.setFillViewport(true);

        LinearLayout col = new LinearLayout(activity);
        col.setOrientation(LinearLayout.VERTICAL);
        int pad = dp(activity, 20);
        col.setPadding(pad, dp(activity, 8), pad, dp(activity, 8));

        // ── 文件名 ──
        TextView nameLabel = new TextView(activity);
        nameLabel.setText("\u6587\u4ef6\u540d");  // 文件名
        nameLabel.setTextSize(12);
        nameLabel.setTypeface(OxFonts.medium(activity));
        nameLabel.setTextColor(color("muted", 0xFF666D60));
        nameLabel.setIncludeFontPadding(false);
        col.addView(nameLabel, lpMatchWrap());

        EditText nameInput = OxInput.raw(activity);
        nameInput.setText(fileName);
        nameInput.setSingleLine(true);
        nameInput.setInputType(InputType.TYPE_CLASS_TEXT);
        nameInput.setTextSize(15);
        nameInput.setTypeface(OxFonts.regular(activity));
        nameInput.setTextColor(color("foreground", 0xFF0A251F));
        nameInput.setHintTextColor(color("muted", 0xFF666D60));
        nameInput.setHint("\u4f8b\uff1aAGENTS.md");  // 例：AGENTS.md
        nameInput.setBackground(null);
        nameInput.setPadding(0, dp(activity, 6), 0, dp(activity, 6));
        nameInput.setTag("fileNameInput");
        LinearLayout.LayoutParams nameLp = lpMatchWrap();
        nameLp.topMargin = dp(activity, 4);
        col.addView(nameInput, nameLp);

        // 分隔线
        col.addView(divider(activity), dividerLp(activity));

        // ── 内容 ──
        TextView contentLabel = new TextView(activity);
        contentLabel.setText("\u5185\u5bb9");  // 内容
        contentLabel.setTextSize(12);
        contentLabel.setTypeface(OxFonts.medium(activity));
        contentLabel.setTextColor(color("muted", 0xFF666D60));
        contentLabel.setIncludeFontPadding(false);
        LinearLayout.LayoutParams clLp = lpMatchWrap();
        clLp.topMargin = dp(activity, 14);
        col.addView(contentLabel, clLp);

        EditText contentInput = OxInput.raw(activity);
        contentInput.setText(content);
        contentInput.setSingleLine(false);
        contentInput.setGravity(Gravity.TOP | Gravity.START);
        contentInput.setInputType(InputType.TYPE_CLASS_TEXT
                | InputType.TYPE_TEXT_FLAG_MULTI_LINE
                | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        contentInput.setTextSize(14);
        // H-07：等宽字体——markdown 结构对齐要靠它。
        contentInput.setTypeface(monoTypeface(activity));
        contentInput.setTextColor(color("foreground", 0xFF0A251F));
        contentInput.setHintTextColor(color("muted", 0xFF666D60));
        contentInput.setHint("\u5728\u8fd9\u91cc\u5199\u5185\u5bb9\u2026");  // 在这里写内容…
        contentInput.setBackground(null);
        contentInput.setPadding(0, dp(activity, 6), 0, dp(activity, 6));
        contentInput.setMinLines(10);
        contentInput.setTag("fileContentInput");
        LinearLayout.LayoutParams contentLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        contentLp.topMargin = dp(activity, 4);
        contentLp.bottomMargin = dp(activity, 12);
        col.addView(contentInput, contentLp);

        scroll.addView(col, new ScrollView.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        final String originalName = fileName;
        final String originalContent = content;

        String title = isNew
                ? "\u65b0\u5efa\u6587\u4ef6"   // 新建文件
                : "\u7f16\u8f91\u6587\u4ef6";  // 编辑文件

        OxDialog.sheetContent(activity, title, scroll,
                "\u4fdd\u5b58",  // 保存
                () -> {
                    String name = nameInput.getText().toString().trim();
                    if (name.isEmpty()) {
                        OxDialog.toast(activity, "\u6587\u4ef6\u540d\u4e0d\u80fd\u4e3a\u7a7a");
                        return;
                    }
                    // H-07：自动加 .md
                    if (!name.contains(".")) name = name + ".md";
                    String body = contentInput.getText().toString();
                    boolean renamed = !name.equals(originalName);
                    onSave.onSave(name, body, renamed);
                });
    }

    /**
     * 有改动时确认放弃。
     *
     * <p>H-07：编辑时如果内容有改动，返回前弹确认。
     *
     * @return true = 用户确认放弃
     */
    public static boolean confirmDiscard(@NonNull Activity activity,
                                         @NonNull String originalName,
                                         @NonNull String originalContent,
                                         @NonNull String currentName,
                                         @NonNull String currentContent) {
        if (originalName.equals(currentName) && originalContent.equals(currentContent)) {
            return true;  // 没改动，直接放行
        }
        OxDialog.confirm(activity,
                "\u653e\u5f03\u4fee\u6539\uff1f",  // 放弃修改？
                "\u4f60\u6709\u672a\u4fdd\u5b58\u7684\u6539\u52a8\u3002",  // 你有未保存的改动。
                "\u653e\u5f03",  // 放弃
                () -> { /* 调用方自己关页面 */ });
        return false;
    }

    /** 文件名是否已带扩展名。 */
    public static boolean hasExtension(@NonNull String name) {
        return name.contains(".");
    }

    /** 补 .md 扩展名（已有扩展名则不动）。 */
    @NonNull
    public static String ensureMarkdownExtension(@NonNull String name) {
        String n = name.trim();
        if (n.isEmpty()) return n;
        return n.contains(".") ? n : n + ".md";
    }

    /** 内容是否改动过。 */
    public static boolean isDirty(@NonNull String original, @NonNull String current) {
        return !original.equals(current);
    }

    private static View divider(@NonNull Activity a) {
        View v = new View(a);
        v.setBackgroundColor(color("borderColor", 0xFFDAD9CD));
        return v;
    }

    private static LinearLayout.LayoutParams dividerLp(@NonNull Activity a) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, Math.max(1, dp(a, 1)));
        lp.topMargin = dp(a, 10);
        return lp;
    }

    private static LinearLayout.LayoutParams lpMatchWrap() {
        return new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
    }

    private static int dp(@NonNull Activity a, int v) {
        return Math.round(v * a.getResources().getDisplayMetrics().density);
    }
}
