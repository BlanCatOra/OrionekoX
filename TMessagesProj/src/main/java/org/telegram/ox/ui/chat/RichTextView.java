package org.telegram.ox.ui.chat;

import android.content.Context;
import android.graphics.Typeface;
import android.text.SpannableStringBuilder;
import android.text.Spanned;
import android.text.TextPaint;
import android.text.method.LinkMovementMethod;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.text.style.ClickableSpan;
import android.text.style.ReplacementSpan;
import android.text.style.ForegroundColorSpan;
import android.text.style.RelativeSizeSpan;
import android.text.style.StrikethroughSpan;
import android.text.style.StyleSpan;
import android.text.style.TypefaceSpan;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.shell.OxMaterial;
import org.telegram.ox.ui.shell.OxPresentation;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

import java.util.ArrayList;
import java.util.List;

/**
 * 消息正文的原生结构化阅读视图。
 *
 * <p>把 {@link RichText} 解析出的块画成真正的排版：标题按级别、列表带缩进、
 * 代码块等宽带底、表格按列对齐、公式居中、引用带竖线。全部用原生 View 和
 * Spannable，一条消息不开 WebView。
 *
 * <p>原文不改写：{@link RichText.Block#text} 和源码区间保持原样，复制和模型
 * 历史继续拿 {@code msg.text()}。这里只决定同一批字符怎么排。
 *
 * <p>流式尾部按字面处理：没闭合的围栏仍画成代码块但没有收尾边距，半截表格
 * 退回段落，不做任何补全。
 */
final class RichTextView extends LinearLayout {

    /** 点击链接的回调。 */
    interface OnLink {
        void onLink(@NonNull String target);
    }

    /** 超过这个长度就退回单 TextView，避免一屏几百个块拖慢布局。 */
    static final int MAX_BLOCKS = 400;

    @NonNull private final List<TextView> textViews = new ArrayList<>();
    @NonNull private final List<View> decorations = new ArrayList<>();
    @Nullable private OnLink onLink;
    @Nullable private RichText.Display[] displays;
    @Nullable private RichText.Block[] blocks;
    /** 上一次绑定的原文，用来判断是不是流式追加。 */
    @Nullable private String bound;

    private int textColor = 0xFF1D1D1F;

    /**
     * 当前消息的作用域（2026-11-12，UI-14）。
     *
     * <p>之前 resolveColors 传 null，正文永远用全局色——
     * 用户给某条消息单独配的文字色看不到。
     */
    @Nullable private org.telegram.ox.ui.skin.ScopeKey scope;
    private int secondaryColor = 0xFF51545B;
    private int mutedColor = 0xFF72767F;
    private int accentColor = 0xFF486A24;
    private int codeBackground = 0x0F000000;
    private int surfaceColor = 0xFFFFFFFF;
    private int borderColor = 0x1A000000;
    private int ruleColor = 0x33000000;

    RichTextView(@NonNull Context context) {
        super(context);
        setOrientation(VERTICAL);
        setLayoutParams(new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    }

    void setOnLink(@Nullable OnLink l) {
        onLink = l;
    }

    /**
     * 绑定正文。
     *
     * @param source 原始正文，逐字不改
     * @return 是否走了结构化排版
     */
    boolean bind(@Nullable String source) {
        String text = source == null ? "" : source;
        // 流式追加：新正文以旧正文为前缀时，前面的块不可能变，
        // 只重建最后一块。否则每来一个 chunk 都要重排整条消息。
        if (bound != null && text.length() >= bound.length() && text.startsWith(bound)) {
            return append(text);
        }
        return full(text);
    }

    private boolean full(@NonNull String text) {
        // P6 接线：剥离 vocal events（[笑] / [叹气] 等）。
        //
        // 为什么需要这一步：v4 P6 写了 OxVoiceMessageSender 的
        // stripVocalEvents / extractVocalEvents / KNOWN_VOCALS（10 种），
        // 但一处都没被调用。模型输出里的 [笑] 会原样显示给用户——
        // 那是给 TTS 的标记，不是给人看的文字。
        //
        // 只剥「已知」的 10 种；不认识的方括号内容原样保留
        // （可能是正常文本如 [附录A]）。
        //
        // 剥离失败时用原文——接线不会把消息搞没。
        String display = text;
        try {
            java.util.List<String> vocals = new java.util.ArrayList<>();
            String stripped = org.telegram.ox.voice.OxVoiceMessageSender
                    .stripVocalEvents(text, vocals);
            if (!vocals.isEmpty() && stripped != null && !stripped.trim().isEmpty()) {
                display = stripped;
            }
        } catch (Throwable ignored) {
            // 剥离失败用原文
        }
        List<RichText.Block> parsed = RichText.parse(display);
        if (!RichText.structured(parsed) || parsed.size() > MAX_BLOCKS) {
            clear();
            return false;
        }
        blocks = parsed.toArray(new RichText.Block[0]);
        displays = new RichText.Display[blocks.length];
        for (int i = 0; i < blocks.length; i++) displays[i] = RichText.display(blocks[i]);
        bound = display;
        rebuild();
        return true;
    }

    /**
     * 流式增量：复用旧块，只重算尾部。
     *
     * <p>旧正文是新正文的前缀，所以除了最后一块（可能还在长）之外，
     * 前面所有块的源码区间和内容都不变。这里保留它们，只重新解析
     * 从最后一个块起点开始的尾部。
     *
     * <p>如果尾部解析结果跟旧块数一样且最后一块内容没变，就什么都不做，
     * 避免无意义的 requestLayout。
     */
    private boolean append(@NonNull String text) {
        if (blocks == null || displays == null || blocks.length == 0) return full(text);
        RichText.Block last = blocks[blocks.length - 1];
        // 从最后一块的起点重解析；它之前的块一定没变。
        int from = last.start;
        List<RichText.Block> tail = RichText.parse(text.substring(from));
        if (tail.isEmpty()) return full(text);

        int keep = blocks.length - 1;
        RichText.Block[] nextBlocks = new RichText.Block[keep + tail.size()];
        RichText.Display[] nextDisplays = new RichText.Display[nextBlocks.length];
        for (int i = 0; i < keep; i++) {
            nextBlocks[i] = blocks[i];
            nextDisplays[i] = displays[i];
        }
        for (int i = 0; i < tail.size(); i++) {
            RichText.Block block = tail.get(i);
            // 尾部解析出来的偏移是相对 from 的，换回整条正文的坐标。
            nextBlocks[keep + i] = offset(block, from);
            nextDisplays[keep + i] = RichText.display(nextBlocks[keep + i]);
        }

        // 结构没变就只换文字，不重建视图。
        if (nextBlocks.length == blocks.length && sameShape(blocks, nextBlocks)) {
            blocks = nextBlocks;
            displays = nextDisplays;
            bound = text;
            updateTail();
            return true;
        }

        blocks = nextBlocks;
        displays = nextDisplays;
        bound = text;
        rebuild();
        return true;
    }

    /** 两个块的类型、级别、标记一致，说明只是内容变长。 */
    private static boolean sameShape(@NonNull RichText.Block[] a, @NonNull RichText.Block[] b) {
        if (a.length != b.length) return false;
        for (int i = 0; i < a.length - 1; i++) {
            if (a[i].kind != b[i].kind || a[i].level != b[i].level) return false;
            if (!a[i].marker.equals(b[i].marker)) return false;
        }
        RichText.Block x = a[a.length - 1];
        RichText.Block y = b[b.length - 1];
        return x.kind == y.kind && x.level == y.level && x.marker.equals(y.marker)
                && x.closed == y.closed;
    }

    /** 只把最后一块的文字换掉，不动前面的视图。 */
    private void updateTail() {
        if (blocks == null || displays == null || blocks.length == 0) return;
        int index = blocks.length - 1;
        RichText.Block block = blocks[index];
        RichText.Display shown = displays[index];
        // 找到最后一块对应的那个子 View。
        View tail = getChildAt(getChildCount() - 1);
        if (tail == null) {
            rebuild();
            return;
        }
        if (block.kind == RichText.Kind.PARAGRAPH && tail instanceof TextView) {
            ((TextView) tail).setText(styled(shown, RichTextStyle.BODY_SP(scope)));
            return;
        }
        if (block.kind == RichText.Kind.CODE) {
            updateCodeTail(tail, block);
            return;
        }
        // 其他类型（表格、公式、标题）在流式里变化不频繁，重建即可。
        rebuild();
    }

    /** 代码块流式：只换代码文字，不重建外壳。 */
    private void updateCodeTail(@NonNull View wrap, @NonNull RichText.Block block) {
        if (!(wrap instanceof LinearLayout)) {
            rebuild();
            return;
        }
        LinearLayout box = (LinearLayout) wrap;
        TextView code = null;
        for (int i = 0; i < box.getChildCount(); i++) {
            View child = box.getChildAt(i);
            if (child instanceof HorizontalScrollView) {
                View inner = ((HorizontalScrollView) child).getChildAt(0);
                if (inner instanceof TextView) code = (TextView) inner;
            }
        }
        if (code == null) {
            rebuild();
            return;
        }
        code.setText(block.text == null ? "" : block.text);
    }

    /** 把块及其行内片段整体平移 {@code delta}。 */
    @NonNull
    private static RichText.Block offset(@NonNull RichText.Block block, int delta) {
        if (delta == 0) return block;
        return new RichText.Block(block.kind, block.start + delta, block.end + delta,
                block.level, block.marker, block.closed, block.text, block.spans, block.rows);
    }

    /** 皮肤或字号变了，重取颜色，不重建结构。 */
    void restyle() {
        resolveColors();
        for (TextView view : textViews) view.setTextColor(textColor);
        rebuild();
    }

    /** 设置作用域并重取颜色（2026-11-12，UI-14）。 */
    void setScope(@Nullable org.telegram.ox.ui.skin.ScopeKey s) {
        this.scope = s;
        restyle();
    }

    private void resolveColors() {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, scope);
        textColor = page.color("foreground", 0xFF0A251F);
        secondaryColor = page.color("secondary", 0xFF4C5C4F);
        mutedColor = page.color("muted", 0xFF666D60);
        accentColor = page.color("accentText", 0xFF567500);
        surfaceColor = page.color("background", SkinEngine.isDark() ? 0xFF101318 : 0xFFFFFFFF);
        if (OxMaterial.enabled()) {
            boolean dark = SkinEngine.isDark();
            textColor = OxMaterial.foreground(dark);
            secondaryColor = OxMaterial.muted(dark);
            mutedColor = dark ? 0xFF9A9EA6 : 0xFF72767F;
            surfaceColor = OxMaterial.background(dark);
        }
        // 半透明底叠在页面底上。浅色皮肤的 0x0A/0x14 太淡：代码块边框
        // 只有 1.15:1，语言标签 2.8:1，都在门槛以下。这里按实测调高，
        // 深色皮肤本来够，保持不变。
        boolean dark = SkinEngine.isDark();
        codeBackground = (dark ? 0x1A : 0x12) << 24 | textColor & 0xFFFFFF;
        borderColor = (dark ? 0x24 : 0x2E) << 24 | textColor & 0xFFFFFF;
        ruleColor = (dark ? 0x3D : 0x38) << 24 | textColor & 0xFFFFFF;
    }

    private void clear() {
        removeAllViews();
        textViews.clear();
        decorations.clear();
        displays = null;
        blocks = null;
        bound = null;
    }

    // ---------- 构建 ----------

    private void rebuild() {
        removeAllViews();
        textViews.clear();
        decorations.clear();
        if (blocks == null || displays == null) return;
        boolean first = true;
        for (int i = 0; i < blocks.length; i++) {
            RichText.Block block = blocks[i];
            if (block.kind == RichText.Kind.BLANK) continue;
            View view = build(block, displays[i]);
            if (view == null) continue;
            // 复用块自己给的布局参数：分隔线这类没有内容的 View 一旦被
            // 改成 WRAP_CONTENT 就会量成 0 高，等于没画。
            LinearLayout.LayoutParams lp = view.getLayoutParams() instanceof LinearLayout.LayoutParams
                    ? (LinearLayout.LayoutParams) view.getLayoutParams()
                    : new LinearLayout.LayoutParams(
                            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            if (!first) lp.topMargin = dp(block.kind == RichText.Kind.HEADING
                    ? RichTextStyle.BLOCK_GAP + RichTextStyle.HEADING_GAP_TOP
                    : RichTextStyle.BLOCK_GAP);
            addView(view, lp);
            first = false;
        }
    }

    @Nullable
    private View build(@NonNull RichText.Block block, @NonNull RichText.Display shown) {
        switch (block.kind) {
            case HEADING:
                return heading(block, shown);
            case LIST_ITEM:
                return listItem(block, shown);
            case QUOTE:
                return quote(block, shown);
            case CODE:
                return code(block);
            case TABLE:
                return table(block);
            case FORMULA:
                return formula(block, shown);
            case RULE:
                return rule();
            case PARAGRAPH:
            default:
                return paragraph(shown);
        }
    }

    @NonNull
    private TextView paragraph(@NonNull RichText.Display shown) {
        float sp = RichTextStyle.BODY_SP(scope);
        TextView view = textView(sp, RichTextStyle.BODY_LINE_MULT(scope));
        view.setText(styled(shown, sp));
        return view;
    }

    @NonNull
    private TextView heading(@NonNull RichText.Block block, @NonNull RichText.Display shown) {
        int level = Math.max(1, Math.min(6, block.level));
        float size = RichTextStyle.HEADING_SP[level - 1];
        TextView view = textView(size, RichTextStyle.HEADING_LINE_MULT);
        view.setTypeface(OxFonts.medium(getContext()));
        SpannableStringBuilder builder = styled(shown, size);
        // 标题整体加粗，但保留里面的行内代码等样式。
        builder.setSpan(new StyleSpan(Typeface.BOLD), 0, builder.length(),
                Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        view.setText(builder);
        view.setAccessibilityHeading(true);
        return view;
    }

    @NonNull
    private View listItem(@NonNull RichText.Block block, @NonNull RichText.Display shown) {
        LinearLayout row = new LinearLayout(getContext());
        row.setOrientation(HORIZONTAL);
        row.setGravity(Gravity.TOP);

        int level = Math.max(0, Math.min(8, block.level));
        String marker = block.marker == null || block.marker.isEmpty() ? "•" : block.marker;

        float sp = RichTextStyle.BODY_SP(scope);
        float lh = RichTextStyle.BODY_LINE_MULT(scope);
        TextView bullet = new TextView(getContext());
        bullet.setText(marker);
        bullet.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        bullet.setTypeface(OxFonts.regular(getContext()));
        bullet.setIncludeFontPadding(false);
        bullet.setLineSpacing(0, lh);
        bullet.setTextColor(secondaryColor);
        LinearLayout.LayoutParams bulletLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        bulletLp.leftMargin = dp(RichTextStyle.LIST_INDENT * level);
        bulletLp.rightMargin = dp(RichTextStyle.LIST_MARKER_GAP);
        row.addView(bullet, bulletLp);

        TextView body = textView(sp, lh);
        body.setText(styled(shown, sp));
        row.addView(body, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // 列表项不再单独参与块间距计算，外层统一加。
        return row;
    }

    @NonNull
    private View quote(@NonNull RichText.Block block, @NonNull RichText.Display shown) {
        LinearLayout row = new LinearLayout(getContext());
        row.setOrientation(HORIZONTAL);

        View bar = new View(getContext());
        bar.setBackground(OxPresentation.rounded(accentColor, 0,
                dp(RichTextStyle.QUOTE_BAR_W), 0));
        LinearLayout.LayoutParams barLp = new LinearLayout.LayoutParams(
                dp(RichTextStyle.QUOTE_BAR_W), ViewGroup.LayoutParams.MATCH_PARENT);
        barLp.rightMargin = dp(RichTextStyle.QUOTE_GAP);
        row.addView(bar, barLp);

        float sp = RichTextStyle.BODY_SP(scope);
        TextView body = textView(sp, RichTextStyle.BODY_LINE_MULT(scope));
        body.setText(styled(shown, sp));
        body.setTextColor(secondaryColor);
        row.addView(body, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        return row;
    }

    @NonNull
    private View code(@NonNull RichText.Block block) {
        LinearLayout wrap = new LinearLayout(getContext());
        wrap.setOrientation(VERTICAL);
        wrap.setBackground(OxPresentation.rounded(codeBackground, borderColor,
                dp(RichTextStyle.CODE_RADIUS), dp(0.7f)));
        int pad = dp(RichTextStyle.CODE_PAD);
        wrap.setPadding(pad, pad, pad, pad);

        // 语言标签：只有写了围栏语言才显示，不猜。
        String language = block.marker == null ? "" : block.marker.trim();
        if (!language.isEmpty()) {
            TextView tag = new TextView(getContext());
            tag.setText(language);
            tag.setTextSize(TypedValue.COMPLEX_UNIT_SP, 10.5f);
            tag.setTypeface(OxFonts.mono());
            tag.setIncludeFontPadding(false);
            // 用 secondary 而不是 muted：muted 在浅色皮肤的代码块底上
            // 只有 2.8:1，低于 3:1 门槛。
            tag.setTextColor(secondaryColor);
            tag.setLetterSpacing(0.06f);
            LinearLayout.LayoutParams tagLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            tagLp.bottomMargin = dp(6);
            wrap.addView(tag, tagLp);
        }

        // 代码横向滚动，不折行：折行会破坏缩进和列对齐。
        HorizontalScrollView scroll = new HorizontalScrollView(getContext());
        scroll.setHorizontalScrollBarEnabled(false);
        scroll.setFillViewport(false);

        TextView code = new TextView(getContext());
        code.setText(block.text == null ? "" : block.text);
        code.setTextSize(TypedValue.COMPLEX_UNIT_SP, RichTextStyle.CODE_SP);
        code.setTypeface(OxFonts.mono());
        code.setIncludeFontPadding(false);
        code.setLineSpacing(0, RichTextStyle.CODE_LINE_MULT);
        code.setTextColor(textColor);
        code.setHorizontallyScrolling(true);
        code.setSingleLine(false);
        // 代码要能精确选中复制，保留原生选择行为。
        code.setTextIsSelectable(true);
        scroll.addView(code, new HorizontalScrollView.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        wrap.addView(scroll, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        if (!block.closed) {
            // 流式尾部：明确标出还没收尾，不假装代码已经完整。
            TextView pending = new TextView(getContext());
            pending.setText("仍在输出");
            pending.setTextSize(TypedValue.COMPLEX_UNIT_SP, 10.5f);
            pending.setTypeface(OxFonts.regular(getContext()));
            pending.setIncludeFontPadding(false);
            pending.setTextColor(secondaryColor);
            LinearLayout.LayoutParams pendingLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            pendingLp.topMargin = dp(6);
            wrap.addView(pending, pendingLp);
        }
        return wrap;
    }

    @NonNull
    private View table(@NonNull RichText.Block block) {
        List<List<String>> rows = block.rows;
        if (rows == null || rows.isEmpty()) return paragraph(RichText.displayOf(block.text));

        int columns = 0;
        for (List<String> row : rows) columns = Math.max(columns, row.size());
        if (columns == 0) return paragraph(RichText.displayOf(block.text));

        // 每列按内容量宽度：等分会让「Name」被压成「Nam/e」。
        // 先量出每列最宽的那个单元格，再按比例分配可用宽度。
        int padH = dp(RichTextStyle.CELL_PAD_H);
        int padV = dp(RichTextStyle.CELL_PAD_V);
        // 测量必须用真正渲染的那个字体：DM Sans 比默认字体宽，
        // 用默认字体量出来的宽度会让「Value」在真机上断成「Valu/e」。
        TextPaint measure = new TextPaint();
        measure.setAntiAlias(true);
        measure.setTextSize(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_SP, RichTextStyle.TABLE_SP,
                getResources().getDisplayMetrics()));
        int[] widths = new int[columns];
        for (int r = 0; r < rows.size(); r++) {
            List<String> row = rows.get(r);
            measure.setTypeface(r == 0 ? OxFonts.medium(getContext()) : OxFonts.regular(getContext()));
            for (int c = 0; c < columns; c++) {
                String cell = c < row.size() ? row.get(c) : "";
                RichText.Display shown = RichText.displayOf(cell);
                widths[c] = Math.max(widths[c], (int) Math.ceil(measure.measureText(shown.text)));
            }
        }

        LinearLayout grid = new LinearLayout(getContext());
        grid.setOrientation(VERTICAL);
        grid.setBackground(OxPresentation.rounded(0x00000000, borderColor,
                dp(RichTextStyle.TABLE_RADIUS), dp(0.7f)));
        grid.setClipToOutline(true);

        for (int r = 0; r < rows.size(); r++) {
            List<String> row = rows.get(r);
            LinearLayout line = new LinearLayout(getContext());
            line.setOrientation(HORIZONTAL);
            line.setBaselineAligned(false);
            if (r > 0) {
                View divider = new View(getContext());
                divider.setBackgroundColor(borderColor);
                grid.addView(divider, new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, Math.max(1, dp(0.7f))));
            }
            for (int c = 0; c < columns; c++) {
                String cell = c < row.size() ? row.get(c) : "";
                RichText.Display shown = RichText.displayOf(cell);
                TextView view = new TextView(getContext());
                view.setTextSize(TypedValue.COMPLEX_UNIT_SP, RichTextStyle.TABLE_SP);
                view.setIncludeFontPadding(false);
                view.setLineSpacing(0, RichTextStyle.TABLE_LINE_MULT);
                view.setTextColor(r == 0 ? textColor : secondaryColor);
                if (r == 0) view.setTypeface(OxFonts.medium(getContext()));
                else view.setTypeface(OxFonts.regular(getContext()));
                view.setText(styled(shown, RichTextStyle.TABLE_SP));
                view.setPadding(padH, padV, padH, padV);
                // 宽度按内容给，至少留一个字的余量；文字仍可换行，
                // 但不会因为等分被压成两行。
                // 多留 2dp：字体度量取整后差一像素就会换行。
                LinearLayout.LayoutParams cellLp = new LinearLayout.LayoutParams(
                        Math.max(widths[c] + padH * 2 + dp(2), dp(28)),
                        ViewGroup.LayoutParams.WRAP_CONTENT);
                line.addView(view, cellLp);
                if (c < columns - 1) {
                    View edge = new View(getContext());
                    edge.setBackgroundColor(borderColor);
                    line.addView(edge, new LinearLayout.LayoutParams(
                            Math.max(1, dp(0.7f)), ViewGroup.LayoutParams.MATCH_PARENT));
                }
            }
            grid.addView(line, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }

        // 列多的时候横向滚动，不把字压成一条。
        HorizontalScrollView scroll = new HorizontalScrollView(getContext());
        scroll.setHorizontalScrollBarEnabled(false);
        scroll.addView(grid, new HorizontalScrollView.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        return scroll;
    }

    @NonNull
    private View formula(@NonNull RichText.Block block, @NonNull RichText.Display shown) {
        LinearLayout wrap = new LinearLayout(getContext());
        wrap.setOrientation(VERTICAL);
        wrap.setGravity(Gravity.CENTER_HORIZONTAL);

        TextView view = new TextView(getContext());
        view.setTextSize(TypedValue.COMPLEX_UNIT_SP, RichTextStyle.FORMULA_SP);
        view.setTypeface(OxFonts.serif(getContext()));
        view.setIncludeFontPadding(false);
        view.setGravity(Gravity.CENTER);
        view.setTextColor(textColor);
        // 公式排版引擎尚未接入：这里明确按原文显示，不假装已经渲染成数学式。
        view.setText(shown.text);
        wrap.addView(view, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        if (!block.closed) {
            TextView pending = new TextView(getContext());
            pending.setText("仍在输出");
            pending.setTextSize(TypedValue.COMPLEX_UNIT_SP, 10.5f);
            pending.setIncludeFontPadding(false);
            pending.setTextColor(mutedColor);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            lp.topMargin = dp(4);
            wrap.addView(pending, lp);
        }
        return wrap;
    }

    @NonNull
    private View rule() {
        View line = new View(getContext());
        // 分隔线用比边框更实的颜色：0.7dp 加 14% 透明度在深色底上等于没有。
        line.setBackgroundColor(ruleColor);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, Math.max(1, dp(1)));
        lp.topMargin = dp(RichTextStyle.RULE_GAP - RichTextStyle.BLOCK_GAP);
        lp.bottomMargin = dp(RichTextStyle.RULE_GAP - RichTextStyle.BLOCK_GAP);
        line.setLayoutParams(lp);
        return line;
    }

    // ---------- 行内 ----------

    @NonNull
    private TextView textView(float size, float lineMult) {
        TextView view = new TextView(getContext());
        view.setTextSize(TypedValue.COMPLEX_UNIT_SP, size);
        view.setTypeface(OxFonts.regular(getContext()));
        view.setIncludeFontPadding(false);
        view.setLineSpacing(0, lineMult);
        view.setTextColor(textColor);
        view.setMovementMethod(LinkMovementMethod.getInstance());
        view.setHighlightColor(0x00000000);
        textViews.add(view);
        return view;
    }

    /**
     * 把显示文本和行内片段拼成 Spannable。
     *
     * <p>偏移来自 {@link RichText.Display}，已经对 {@code shown.text} 有效，
     * 所以这里不再做任何位置修正。
     */
    @NonNull
    private SpannableStringBuilder styled(@NonNull RichText.Display shown, float size) {
        SpannableStringBuilder builder = new SpannableStringBuilder(shown.text);
        for (RichText.Span span : shown.spans) {
            if (span.start < 0 || span.end > builder.length() || span.end <= span.start) continue;
            switch (span.style) {
                case STRONG:
                    builder.setSpan(new StyleSpan(Typeface.BOLD), span.start, span.end,
                            Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                    break;
                case EMPHASIS:
                    builder.setSpan(new StyleSpan(Typeface.ITALIC), span.start, span.end,
                            Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                    break;
                case STRIKE:
                    builder.setSpan(new StrikethroughSpan(), span.start, span.end,
                            Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                    break;
                case CODE:
                    // 用自绘圆角底而不是 BackgroundColorSpan：后者铺满整行高，
                    // 在 1.5 倍行高下变成一块灰砖，看不出是行内代码。
                    builder.setSpan(new InlineCodeSpan(codeBackground, textColor), span.start, span.end,
                            Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                    break;
                case MATH:
                    builder.setSpan(new TypefaceSpan("serif"), span.start, span.end,
                            Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                    builder.setSpan(new StyleSpan(Typeface.ITALIC), span.start, span.end,
                            Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                    break;
                case LINK:
                    builder.setSpan(new LinkSpan(span.target), span.start, span.end,
                            Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                    break;
                default:
                    break;
            }
        }
        return builder;
    }

    /**
     * 行内代码：等宽 + 贴合字形的圆角底色。
     *
     * <p>{@code ReplacementSpan} 能拿到这一段的实际宽度和字体度量，
     * 所以底色只包住文字本身，不会铺满整行高度。
     */
    private static final class InlineCodeSpan extends ReplacementSpan {
        private final int background;
        private final int foreground;
        private final float padH;
        private final float radius;

        InlineCodeSpan(int background, int foreground) {
            this.background = background;
            this.foreground = foreground;
            this.padH = 3f;
            this.radius = 4f;
        }

        @Override
        public int getSize(@NonNull Paint paint, CharSequence text, int start, int end,
                           @Nullable Paint.FontMetricsInt metrics) {
            Paint old = new Paint(paint);
            paint.setTypeface(Typeface.MONOSPACE);
            paint.setTextSize(paint.getTextSize() * 0.92f);
            int width = Math.round(paint.measureText(text, start, end) + padH * 2);
            if (metrics != null) {
                Paint.FontMetricsInt fm = paint.getFontMetricsInt();
                metrics.ascent = fm.ascent;
                metrics.descent = fm.descent;
                metrics.top = fm.top;
                metrics.bottom = fm.bottom;
            }
            paint.set(old);
            return width;
        }

        @Override
        public void draw(@NonNull Canvas canvas, CharSequence text, int start, int end,
                         float x, int top, int y, int bottom, @NonNull Paint paint) {
            Paint old = new Paint(paint);
            paint.setTypeface(Typeface.MONOSPACE);
            paint.setTextSize(paint.getTextSize() * 0.92f);
            Paint.FontMetricsInt fm = paint.getFontMetricsInt();
            // 底色只包住字形上下沿，不占满行高。
            float ascent = y + fm.ascent;
            float descent = y + fm.descent;
            float inset = (descent - ascent) * 0.12f;
            RectF box = new RectF(x, ascent - inset, x + getSize(paint, text, start, end, null),
                    descent + inset);
            Paint fill = new Paint();
            fill.setAntiAlias(true);
            fill.setColor(background);
            canvas.drawRoundRect(box, radius, radius, fill);
            paint.setColor(foreground);
            canvas.drawText(text, start, end, x + padH, y, paint);
            paint.set(old);
        }
    }

    /** 链接：用强调色 + 下划线，点击交给宿主处理，不直接开浏览器。 */
    private final class LinkSpan extends ClickableSpan {
        @Nullable private final String target;

        LinkSpan(@Nullable String target) {
            this.target = target;
        }

        @Override
        public void updateDrawState(@NonNull TextPaint paint) {
            paint.setColor(accentColor);
            paint.setUnderlineText(true);
        }

        @Override
        public void onClick(@NonNull View widget) {
            if (target != null && onLink != null) onLink.onLink(target);
        }
    }

    private int dp(float value) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, value, getResources().getDisplayMetrics()));
    }
}
