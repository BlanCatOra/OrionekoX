package org.telegram.ox.ui.chat;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;

/**
 * 消息正文的无损块/行内投影，供原生分块阅读排版使用。
 *
 * <p>原文永远不改写：每个块都带源码偏移，把所有块的
 * {@code source.substring(start, end)} 依次拼起来就是原文。块只描述
 * 同一批字符怎么排，复制和模型历史继续用原始字符串。
 *
 * <p>流式尾部按字面处理：没闭合的围栏仍是 {@link Kind#CODE} 块，但
 * {@code closed == false}；没闭合的链接、强调和半截表格都退回普通段落，
 * 不注入任何可碰撞的占位符。货币 {@code $5} 不会被当成公式。
 *
 * <p>纯 Java，不引 {@code android.*}，所以能跟 {@link TextChunks} 一样
 * 跑普通 JUnit，不需要 Robolectric。
 */
final class RichText {

    /** 超过这个长度的正文只按纯文本显示，避免解析拖慢主线程。 */
    static final int MAX_SOURCE = 100000;

    /** 单条消息最多切这么多块。 */
    static final int MAX_BLOCKS = 2000;

    /** 超过这个长度的块不做行内解析。 */
    static final int MAX_INLINE = 20000;

    /** 单条消息最多这么多行内片段。 */
    static final int MAX_SPANS = 4000;

    /** 行内嵌套最多这么深，防止恶意输入把栈打穿。 */
    private static final int MAX_DEPTH = 8;

    private RichText() {
    }

    /** 块类型。 */
    enum Kind { PARAGRAPH, HEADING, LIST_ITEM, QUOTE, CODE, TABLE, FORMULA, RULE, BLANK }

    /** 行内样式。 */
    enum Style { STRONG, EMPHASIS, STRIKE, CODE, LINK, MATH }

    /** 一段行内样式，偏移相对所属块的 {@link Block#text}。 */
    static final class Span {
        final Style style;
        final int start;
        final int end;
        /** 链接目标；其他样式为 null。 */
        final String target;

        Span(Style style, int start, int end, String target) {
            this.style = style;
            this.start = start;
            this.end = end;
            this.target = target;
        }
    }

    /** 一个排版块。 */
    static final class Block {
        final Kind kind;
        /** 源码起点（含）。 */
        final int start;
        /** 源码终点（不含）。 */
        final int end;
        /** 标题级别 1-6；列表缩进级别；其余 0。 */
        final int level;
        /** 列表标记、代码围栏语言；其余空串。 */
        final String marker;
        /** CODE/FORMULA 是否有闭合围栏；流式尾部为 false。 */
        final boolean closed;
        /** 去掉标记后的显示文本。 */
        final String text;
        /** 相对 {@link #text} 的行内片段。 */
        final List<Span> spans;
        /** TABLE 的单元格，已按最大列数补齐；其余为空。 */
        final List<List<String>> rows;

        Block(Kind kind, int start, int end, int level, String marker, boolean closed,
              String text, List<Span> spans, List<List<String>> rows) {
            this.kind = kind;
            this.start = start;
            this.end = end;
            this.level = level;
            this.marker = marker;
            this.closed = closed;
            this.text = text;
            this.spans = spans;
            this.rows = rows;
        }
    }

    /** 一行源码，{@code end} 不含换行符。 */
    private static final class Line {
        final int start;
        final int end;

        Line(int start, int end) {
            this.start = start;
            this.end = end;
        }
    }

    /** 正在拼的块，还没算源码终点。 */
    private static final class Draft {
        Kind kind = Kind.PARAGRAPH;
        int level;
        String marker = "";
        boolean closed = true;
        String text = "";
        List<Span> spans = Collections.emptyList();
        List<List<String>> rows = Collections.emptyList();
        int next;
    }

    private static final Comparator<Span> BY_START = new Comparator<Span>() {
        @Override
        public int compare(Span a, Span b) {
            if (a.start != b.start) return a.start < b.start ? -1 : 1;
            if (a.end != b.end) return a.end > b.end ? -1 : 1;
            return 0;
        }
    };

    // ---------- 解析 ----------

    /**
     * 把正文切成块。块首尾相接，拼起来就是原文。
     *
     * @param source 原文，可空
     * @return 至少一个块；空正文返回空列表
     */
    static List<Block> parse(String source) {
        String text = source == null ? "" : source;
        if (text.length() > MAX_SOURCE) {
            return Collections.singletonList(plain(text));
        }
        List<Line> lines = lines(text);
        List<Block> blocks = new ArrayList<>();
        int pending = 0;
        int i = 0;
        while (i < lines.size()) {
            if (blank(text, lines.get(i))) {
                i++;
                continue;
            }
            if (blocks.size() >= MAX_BLOCKS) {
                // 预算用完：剩下的原文整段当一个段落，保证还能无损拼回。
                blocks.add(new Block(Kind.PARAGRAPH, pending, text.length(), 0, "", true,
                        text.substring(pending), Collections.<Span>emptyList(),
                        Collections.<List<String>>emptyList()));
                pending = text.length();
                break;
            }
            Draft draft = draft(text, lines, i);
            int next = draft.next;
            while (next < lines.size() && blank(text, lines.get(next))) next++;
            int end = next < lines.size() ? lines.get(next).start : text.length();
            blocks.add(new Block(draft.kind, pending, end, draft.level, draft.marker,
                    draft.closed, draft.text, draft.spans, draft.rows));
            pending = end;
            i = next;
        }
        if (pending < text.length()) {
            // 只剩尾部空行：单独一块，保证无损。
            blocks.add(new Block(Kind.BLANK, pending, text.length(), 0, "", true, "",
                    Collections.<Span>emptyList(), Collections.<List<String>>emptyList()));
        }
        return blocks;
    }

    /** 是否需要分块排版。只有一段纯文字且没有行内样式时走原来的单 TextView。 */
    static boolean structured(List<Block> blocks) {
        if (blocks == null || blocks.isEmpty()) return false;
        for (Block block : blocks) {
            if (block.kind != Kind.PARAGRAPH) return true;
            if (!block.spans.isEmpty()) return true;
        }
        return blocks.size() > 1;
    }

    /** 解析一段行内样式，供表格单元格等复用。 */
    static List<Span> inlineOf(String text) {
        if (text == null || text.isEmpty() || text.length() > MAX_INLINE) {
            return Collections.emptyList();
        }
        List<Span> spans = new ArrayList<>();
        scan(text, 0, text.length(), spans, 0);
        if (spans.isEmpty()) return Collections.emptyList();
        Collections.sort(spans, BY_START);
        return Collections.unmodifiableList(spans);
    }

    // ---------- 显示文本 ----------

    /** 去掉标记后的显示文本和重映射后的行内片段。 */
    static final class Display {
        final String text;
        final List<Span> spans;

        Display(String text, List<Span> spans) {
            this.text = text;
            this.spans = spans;
        }
    }

    /**
     * 把块文本里的标记去掉，得到真正要画的字。
     *
     * <p>{@code **粗**} 画成「粗」，{@code [名](url)} 画成「名」，
     * 反引号、波浪线、美元符号同理。偏移跟着一起挪，所以返回的
     * {@link Span} 直接对 {@link Display#text} 有效。
     *
     * <p>这一步只影响显示：{@link Block#text} 和源码区间保持原样，
     * 复制和模型历史继续拿原文。
     */
    static Display display(Block block) {
        return displayOf(block.text, block.spans);
    }

    /** 给表格单元格这类只有字符串的地方用。 */
    static Display displayOf(String text) {
        if (text == null || text.isEmpty()) return new Display("", Collections.<Span>emptyList());
        return displayOf(text, inlineOf(text));
    }

    private static Display displayOf(String text, List<Span> spans) {
        if (text.isEmpty() || spans.isEmpty()) return new Display(text, spans);
        List<int[]> cuts = new ArrayList<>();
        for (Span span : spans) {
            switch (span.style) {
                case STRONG:
                case STRIKE:
                    cut(cuts, text, span.start, span.end, 2);
                    break;
                case EMPHASIS:
                case MATH:
                    cut(cuts, text, span.start, span.end, 1);
                    break;
                case CODE:
                    cutCode(cuts, text, span.start, span.end);
                    break;
                case LINK:
                    cutLink(cuts, text, span.start, span.end);
                    break;
                default:
                    break;
            }
        }
        if (cuts.isEmpty()) return new Display(text, spans);
        Collections.sort(cuts, BY_CUT);
        StringBuilder out = new StringBuilder(text.length());
        List<int[]> kept = new ArrayList<>();
        int cursor = 0;
        for (int[] range : cuts) {
            if (range[0] < cursor) continue;
            if (range[1] > text.length()) continue;
            out.append(text, cursor, range[0]);
            kept.add(range);
            cursor = range[1];
        }
        out.append(text, cursor, text.length());
        List<Span> moved = new ArrayList<>(spans.size());
        for (Span span : spans) {
            int start = shift(kept, span.start);
            int end = shift(kept, span.end);
            if (end <= start) continue;
            moved.add(new Span(span.style, start, end, span.target));
        }
        return new Display(out.toString(), Collections.unmodifiableList(moved));
    }

    /** 去掉首尾各 {@code n} 个同样的标记字符。 */
    private static void cut(List<int[]> cuts, String text, int start, int end, int n) {
        if (start < 0 || end > text.length() || end - start <= 2 * n) return;
        char marker = text.charAt(start);
        if (marker != '*' && marker != '_' && marker != '~' && marker != '$') return;
        for (int i = 0; i < n; i++) {
            if (text.charAt(start + i) != marker) return;
            if (text.charAt(end - 1 - i) != marker) return;
        }
        cuts.add(new int[]{start, start + n});
        cuts.add(new int[]{end - n, end});
    }

    /** 反引号长度可以不等于 1，两侧必须一样长。 */
    private static void cutCode(List<int[]> cuts, String text, int start, int end) {
        if (start < 0 || end > text.length() || end - start < 2) return;
        int lead = 0;
        while (start + lead < end && text.charAt(start + lead) == '`') lead++;
        int trail = 0;
        while (end - 1 - trail >= start && text.charAt(end - 1 - trail) == '`') trail++;
        if (lead == 0 || lead != trail || end - start <= lead + trail) return;
        cuts.add(new int[]{start, start + lead});
        cuts.add(new int[]{end - trail, end});
    }

    /** 链接只留方括号里的字，去掉 {@code [}、{@code ](url)}。 */
    private static void cutLink(List<int[]> cuts, String text, int start, int end) {
        if (start < 1 || end >= text.length()) return;
        if (text.charAt(start - 1) != '[' || text.charAt(end) != ']') return;
        int open = end + 1;
        if (open >= text.length() || text.charAt(open) != '(') return;
        int close = matchParen(text, open, text.length());
        if (close < 0) return;
        cuts.add(new int[]{start - 1, start});
        cuts.add(new int[]{end, close + 1});
    }

    /** 旧偏移换成新偏移；落在剪裁内部的夹到剪裁起点。 */
    private static int shift(List<int[]> cuts, int offset) {
        int removed = 0;
        for (int[] range : cuts) {
            if (range[1] <= offset) {
                removed += range[1] - range[0];
            } else if (range[0] < offset) {
                removed += offset - range[0];
            } else {
                break;
            }
        }
        return offset - removed;
    }

    private static final Comparator<int[]> BY_CUT = new Comparator<int[]>() {
        @Override
        public int compare(int[] a, int[] b) {
            if (a[0] != b[0]) return a[0] < b[0] ? -1 : 1;
            if (a[1] != b[1]) return a[1] < b[1] ? -1 : 1;
            return 0;
        }
    };

    // ---------- 块 ----------

    private static Block plain(String text) {
        return new Block(Kind.PARAGRAPH, 0, text.length(), 0, "", true, text,
                Collections.<Span>emptyList(), Collections.<List<String>>emptyList());
    }

    private static Draft draft(String text, List<Line> lines, int i) {
        String line = content(text, lines.get(i));
        String trimmed = line.trim();
        if (isFence(trimmed)) return fence(text, lines, i, trimmed);
        if (trimmed.startsWith("$$")) return formula(text, lines, i, trimmed);
        if (isHeading(trimmed)) return heading(trimmed, i);
        if (isRule(trimmed)) return simple(Kind.RULE, "", i + 1);
        if (trimmed.startsWith(">")) return quote(text, lines, i);
        if (isListItem(trimmed)) return listItem(line, i);
        if (isTable(text, lines, i)) return table(text, lines, i);
        return paragraph(text, lines, i);
    }

    private static Draft simple(Kind kind, String text, int next) {
        Draft draft = new Draft();
        draft.kind = kind;
        draft.text = text;
        draft.spans = inlineOf(text);
        draft.next = next;
        return draft;
    }

    private static Draft fence(String text, List<Line> lines, int i, String trimmed) {
        char fence = trimmed.charAt(0);
        int length = 0;
        while (length < trimmed.length() && trimmed.charAt(length) == fence) length++;
        String info = trimmed.substring(length).trim();
        int j = i + 1;
        boolean closed = false;
        while (j < lines.size()) {
            if (isClosingFence(content(text, lines.get(j)).trim(), fence, length)) {
                closed = true;
                break;
            }
            j++;
        }
        int last = closed ? j : lines.size();
        StringBuilder body = new StringBuilder();
        for (int k = i + 1; k < last; k++) {
            if (body.length() > 0) body.append('\n');
            body.append(content(text, lines.get(k)));
        }
        if (!closed) {
            // 流式尾部：源码末尾的换行只是行终止符，不该出现在显示文本里。
            int end = body.length();
            while (end > 0 && body.charAt(end - 1) == '\n') end--;
            body.setLength(end);
        }
        Draft draft = simple(Kind.CODE, body.toString(), closed ? j + 1 : lines.size());
        draft.marker = info;
        draft.closed = closed;
        return draft;
    }

    private static Draft formula(String text, List<Line> lines, int i, String trimmed) {
        if (trimmed.length() > 4 && trimmed.endsWith("$$")) {
            return simple(Kind.FORMULA, trimmed.substring(2, trimmed.length() - 2).trim(), i + 1);
        }
        int j = i + 1;
        boolean closed = false;
        StringBuilder body = new StringBuilder();
        while (j < lines.size()) {
            String line = content(text, lines.get(j)).trim();
            if ("$$".equals(line)) {
                closed = true;
                break;
            }
            if (body.length() > 0) body.append('\n');
            body.append(content(text, lines.get(j)).trim());
            j++;
        }
        Draft draft = simple(Kind.FORMULA, body.toString(), closed ? j + 1 : lines.size());
        draft.closed = closed;
        return draft;
    }

    private static Draft heading(String trimmed, int i) {
        int level = 0;
        while (level < trimmed.length() && trimmed.charAt(level) == '#') level++;
        String body = trimmed.substring(level).trim();
        int end = body.length();
        while (end > 0 && body.charAt(end - 1) == '#') end--;
        if (end < body.length() && (end == 0 || Character.isWhitespace(body.charAt(end - 1)))) {
            body = body.substring(0, end).trim();
        }
        Draft draft = simple(Kind.HEADING, body, i + 1);
        draft.level = Math.min(6, Math.max(1, level));
        return draft;
    }

    private static Draft quote(String text, List<Line> lines, int i) {
        StringBuilder body = new StringBuilder();
        int j = i;
        while (j < lines.size()) {
            String line = content(text, lines.get(j)).trim();
            if (!line.startsWith(">")) break;
            String rest = line.substring(1);
            if (rest.startsWith(" ")) rest = rest.substring(1);
            if (body.length() > 0) body.append('\n');
            body.append(rest);
            j++;
        }
        return simple(Kind.QUOTE, body.toString(), j);
    }

    private static Draft listItem(String line, int i) {
        Draft draft = new Draft();
        draft.kind = Kind.LIST_ITEM;
        draft.next = i + 1;
        java.util.regex.Matcher matcher = LIST.matcher(line);
        if (!matcher.matches()) {
            draft.text = line.trim();
            draft.spans = inlineOf(draft.text);
            return draft;
        }
        draft.level = Math.min(8, matcher.group(1).length() / 2);
        draft.marker = matcher.group(2);
        draft.text = matcher.group(3);
        draft.spans = inlineOf(draft.text);
        return draft;
    }

    private static Draft table(String text, List<Line> lines, int i) {
        List<List<String>> rows = new ArrayList<>();
        StringBuilder raw = new StringBuilder();
        int j = i;
        while (j < lines.size()) {
            String line = content(text, lines.get(j));
            if (line.trim().isEmpty() || line.indexOf('|') < 0) break;
            if (raw.length() > 0) raw.append('\n');
            raw.append(line);
            if (j != i + 1) rows.add(cells(line));
            j++;
        }
        int columns = 0;
        for (List<String> row : rows) columns = Math.max(columns, row.size());
        List<List<String>> padded = new ArrayList<>();
        for (List<String> row : rows) {
            List<String> copy = new ArrayList<>(row);
            while (copy.size() < columns) copy.add("");
            padded.add(Collections.unmodifiableList(copy));
        }
        Draft draft = new Draft();
        draft.kind = Kind.TABLE;
        draft.next = j;
        draft.text = raw.toString();
        draft.rows = Collections.unmodifiableList(padded);
        return draft;
    }

    private static Draft paragraph(String text, List<Line> lines, int i) {
        StringBuilder body = new StringBuilder();
        int j = i;
        while (j < lines.size()) {
            // K-03：每行都 trim。原来直接用 content() 的原始切片，行首缩进和
            // 行尾空格会原样进段落块——渲染出来就是「正文里多出空白」。
            // 中文正文不需要保留行首缩进（markdown 里两个空格是硬换行，
            // 三个以上是代码块，都已经在别的分支处理掉了）。
            String line = content(text, lines.get(j)).trim();
            if (line.isEmpty()) break;
            if (j > i && interrupts(text, lines, j)) break;
            if (body.length() > 0) body.append('\n');
            body.append(line);
            j++;
        }
        return simple(Kind.PARAGRAPH, body.toString(), j);
    }

    /**
     * 这一行会不会打断正在拼的段落。
     *
     * <p>围栏、标题和表格经常紧跟在正文行后面。表格必须在这里判，
     * 否则「说明文字」会把后面的表头一起吞进同一个段落。
     */
    private static boolean interrupts(String text, List<Line> lines, int k) {
        String trimmed = content(text, lines.get(k)).trim();
        return isFence(trimmed) || trimmed.startsWith("$$") || isHeading(trimmed)
                || isRule(trimmed) || trimmed.startsWith(">") || isListItem(trimmed)
                || isTable(text, lines, k);
    }

    // ---------- 行内 ----------

    private static void scan(String s, int from, int to, List<Span> out, int depth) {
        if (depth > MAX_DEPTH) return;
        int i = from;
        while (i < to && out.size() < MAX_SPANS) {
            char c = s.charAt(i);
            if (c == '\\' && i + 1 < to) {
                i += 2;
                continue;
            }
            if (c == '`') {
                int length = run(s, i, to, '`');
                int close = findRun(s, i + length, to, '`', length);
                if (close >= 0) {
                    out.add(new Span(Style.CODE, i, close + length, null));
                    i = close + length;
                    continue;
                }
                i += length;
                continue;
            }
            if (c == '[') {
                // 方括号和圆括号都要配对找：链接文字里可能有嵌套的 []，
                // URL 里也可能有 (b) 这种括号，取第一个就断错了。
                int close = matchBracket(s, i, to);
                if (close > i + 1 && close + 1 < to && s.charAt(close + 1) == '(') {
                    int end = matchParen(s, close + 1, to);
                    if (end > close + 2) {
                        String target = s.substring(close + 2, end).trim();
                        // 去掉可选的 "标题"：URL 后面跟空格和引号时只取 URL。
                        int space = target.indexOf(' ');
                        if (space > 0) target = target.substring(0, space);
                        if (!target.isEmpty()) {
                            out.add(new Span(Style.LINK, i + 1, close, target));
                            scan(s, i + 1, close, out, depth + 1);
                            i = end + 1;
                            continue;
                        }
                    }
                }
                i++;
                continue;
            }
            if (c == '$') {
                // 货币 $5 不能当公式：开头后面是数字或空白就跳过。
                if (i + 1 < to && !Character.isWhitespace(s.charAt(i + 1))
                        && !Character.isDigit(s.charAt(i + 1)) && s.charAt(i + 1) != '$') {
                    int end = indexOf(s, '$', i + 1, to);
                    if (end > i + 1 && end < to && !Character.isWhitespace(s.charAt(end - 1))
                            && (end + 1 >= to || !Character.isDigit(s.charAt(end + 1)))) {
                        out.add(new Span(Style.MATH, i, end + 1, null));
                        i = end + 1;
                        continue;
                    }
                }
                i++;
                continue;
            }
            if (c == '*' || c == '_') {
                if (c == '_' && i > 0 && Character.isLetterOrDigit(s.charAt(i - 1))) {
                    i++;
                    continue;
                }
                int length = run(s, i, to, c);
                if (length >= 2) {
                    int close = findRun(s, i + 2, to, c, 2);
                    if (close > i + 2 && !Character.isWhitespace(s.charAt(i + 2))
                            && !Character.isWhitespace(s.charAt(close - 1))) {
                        out.add(new Span(Style.STRONG, i, close + 2, null));
                        scan(s, i + 2, close, out, depth + 1);
                        i = close + 2;
                        continue;
                    }
                }
                int close = findSingle(s, i + 1, to, c);
                if (close > i + 1 && !Character.isWhitespace(s.charAt(i + 1))
                        && !Character.isWhitespace(s.charAt(close - 1))
                        && (c != '_' || close + 1 >= to || !Character.isLetterOrDigit(s.charAt(close + 1)))) {
                    out.add(new Span(Style.EMPHASIS, i, close + 1, null));
                    scan(s, i + 1, close, out, depth + 1);
                    i = close + 1;
                    continue;
                }
                i += Math.max(1, length);
                continue;
            }
            if (c == '~' && i + 1 < to && s.charAt(i + 1) == '~') {
                int close = indexOf(s, "~~", i + 2, to);
                if (close > i + 2) {
                    out.add(new Span(Style.STRIKE, i, close + 2, null));
                    i = close + 2;
                    continue;
                }
            }
            i++;
        }
    }

    /**
     * 从 {@code open} 处的 {@code [} 找配对的 {@code ]}。
     *
     * <p>按深度配对，所以 {@code [带[嵌套]的说明]} 会返回最外层的右括号。
     * 找不到返回 -1。
     */
    private static int matchBracket(String s, int open, int to) {
        int depth = 0;
        for (int i = open; i < to; i++) {
            char c = s.charAt(i);
            if (c == '\\') {
                i++;
                continue;
            }
            if (c == '[') depth++;
            else if (c == ']') {
                depth--;
                if (depth == 0) return i;
            }
        }
        return -1;
    }

    /**
     * 从 {@code open} 处的 {@code (} 找配对的 {@code )}。
     *
     * <p>URL 里的括号是合法的（{@code a_(b)}），必须按深度配对。
     * 找不到返回 -1。
     */
    private static int matchParen(String s, int open, int to) {
        int depth = 0;
        for (int i = open; i < to; i++) {
            char c = s.charAt(i);
            if (c == '\\') {
                i++;
                continue;
            }
            if (c == '(') depth++;
            else if (c == ')') {
                depth--;
                if (depth == 0) return i;
            }
        }
        return -1;
    }

    /** 在 {@code [from, to)} 内找字符，找不到返回 -1。 */
    private static int indexOf(String s, char c, int from, int to) {
        for (int i = from; i < to; i++) {
            if (s.charAt(i) == c) return i;
        }
        return -1;
    }

    /** 在 {@code [from, to)} 内找子串，找不到返回 -1。 */
    private static int indexOf(String s, String needle, int from, int to) {
        int last = to - needle.length();
        for (int i = from; i <= last; i++) {
            if (s.startsWith(needle, i)) return i;
        }
        return -1;
    }

    private static int run(String s, int from, int to, char c) {
        int i = from;
        while (i < to && s.charAt(i) == c) i++;
        return i - from;
    }

    /** 找长度恰好为 {@code n} 的 {@code c} 序列。 */
    private static int findRun(String s, int from, int to, char c, int n) {
        int i = from;
        while (i + n <= to) {
            if (s.charAt(i) != c) {
                i++;
                continue;
            }
            int length = run(s, i, to, c);
            if (length == n) return i;
            i += length;
        }
        return -1;
    }

    /** 找单独一个 {@code c}，跳过成对的强调标记。 */
    private static int findSingle(String s, int from, int to, char c) {
        int i = from;
        while (i < to) {
            if (s.charAt(i) != c) {
                i++;
                continue;
            }
            int length = run(s, i, to, c);
            if (length == 1) return i;
            i += length;
        }
        return -1;
    }

    // ---------- 行 ----------

    private static List<Line> lines(String text) {
        List<Line> out = new ArrayList<>();
        int start = 0;
        while (true) {
            int newline = text.indexOf('\n', start);
            int end = newline < 0 ? text.length() : newline;
            out.add(new Line(start, end));
            if (newline < 0) break;
            start = newline + 1;
        }
        return out;
    }

    private static String content(String text, Line line) {
        int end = line.end;
        if (end > line.start && text.charAt(end - 1) == '\r') end--;
        return text.substring(line.start, end);
    }

    private static boolean blank(String text, Line line) {
        for (int i = line.start; i < line.end; i++) {
            if (!Character.isWhitespace(text.charAt(i))) return false;
        }
        return true;
    }

    // ---------- 判定 ----------

    private static boolean isFence(String trimmed) {
        if (trimmed.length() < 3) return false;
        char c = trimmed.charAt(0);
        return (c == '`' || c == '~') && run(trimmed, 0, trimmed.length(), c) >= 3;
    }

    private static boolean isClosingFence(String trimmed, char fence, int length) {
        if (trimmed.length() < length) return false;
        int count = run(trimmed, 0, trimmed.length(), fence);
        return count >= length && count == trimmed.length();
    }

    private static boolean isHeading(String trimmed) {
        int level = 0;
        while (level < trimmed.length() && trimmed.charAt(level) == '#') level++;
        if (level == 0 || level > 6) return false;
        return level == trimmed.length() || trimmed.charAt(level) == ' ';
    }

    private static boolean isRule(String trimmed) {
        if (trimmed.length() < 3) return false;
        char c = trimmed.charAt(0);
        if (c != '-' && c != '*' && c != '_') return false;
        for (int i = 1; i < trimmed.length(); i++) {
            if (trimmed.charAt(i) != c) return false;
        }
        return true;
    }

    private static final java.util.regex.Pattern LIST =
            java.util.regex.Pattern.compile("^(\\s*)([-*+]|\\d{1,9}[.)])\\s+(.*)$");

    private static boolean isListItem(String trimmed) {
        return LIST.matcher(trimmed).matches();
    }

    private static boolean isTable(String text, List<Line> lines, int i) {
        if (i + 1 >= lines.size()) return false;
        if (content(text, lines.get(i)).indexOf('|') < 0) return false;
        return isDelimiter(content(text, lines.get(i + 1)));
    }

    private static boolean isDelimiter(String line) {
        String s = line.trim();
        if (s.isEmpty() || s.indexOf('-') < 0) return false;
        if (s.startsWith("|")) s = s.substring(1);
        if (s.endsWith("|")) s = s.substring(0, s.length() - 1);
        String[] cells = s.split("\\|", -1);
        if (cells.length == 0) return false;
        for (String cell : cells) {
            String value = cell.trim();
            if (value.startsWith(":")) value = value.substring(1);
            if (value.endsWith(":")) value = value.substring(0, value.length() - 1);
            if (value.isEmpty()) return false;
            for (int i = 0; i < value.length(); i++) {
                if (value.charAt(i) != '-') return false;
            }
        }
        return true;
    }

    /**
     * 切一行表格的单元格。
     *
     * <p>反引号里的竖线是内容不是分隔符：{@code `x|y`} 必须留在同一个单元格，
     * 否则行内代码会被劈成两半。反斜杠转义的 {@code \|} 同理。
     */
    private static List<String> cells(String line) {
        String s = line.trim();
        if (s.startsWith("|")) s = s.substring(1);
        if (s.endsWith("|") && !s.endsWith("\\|")) s = s.substring(0, s.length() - 1);
        List<String> out = new ArrayList<>();
        StringBuilder cell = new StringBuilder();
        boolean inCode = false;
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c == '\\' && i + 1 < s.length() && s.charAt(i + 1) == '|') {
                cell.append('|');
                i++;
                continue;
            }
            if (c == '`') {
                inCode = !inCode;
                cell.append(c);
                continue;
            }
            if (c == '|' && !inCode) {
                out.add(cell.toString().trim());
                cell.setLength(0);
                continue;
            }
            cell.append(c);
        }
        out.add(cell.toString().trim());
        return out;
    }
}
