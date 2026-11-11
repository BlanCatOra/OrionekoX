package org.telegram.ox.ui.terminal;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * ANSI 转义码解析器。
 *
 * <p><b>为什么需要这个类</b>：2026-11-11 查 G1-4「终端配色预设 ≥ 6 套」时发现，
 * 整个 {@code org.telegram.ox.ui.terminal} 包里 {@code grep -rn "ansi\|ANSI|\033|\u001b"}
 * <b>零命中</b>——终端完全不解析 ANSI 转义码。
 *
 * <p>后果：跑 {@code ls --color} 会看到 {@code ^[[01;34mfile^[[0m} 这样的原始转义码，
 * 或者颜色全丢。这是「终端配色预设」的根本阻塞——没有解析，配色无从谈起。
 *
 * <p><b>这个类做什么</b>：
 * <ul>
 *   <li>解析 SGR（Select Graphic Rendition）序列：{@code ESC[...m}</li>
 *   <li>支持 30-37 / 90-97（前景）、40-47 / 100-107（背景）、1 粗体、2 暗淡、3 斜体、4 下划线、7 反显、0 重置</li>
 *   <li>支持 38;5;N / 48;5;N（256 色）、38;2;R;G;B（真彩）</li>
 *   <li>剥离其他 CSI 序列（光标移动、清屏等）——终端视图是行式的，这些没意义</li>
 *   <li>输出「段」列表：每段带文本 + 前景色 + 背景色 + 样式</li>
 * </ul>
 *
 * <p><b>不做什么</b>：不做光标定位、不做滚动区域、不做字符集切换。
 * 那些需要完整的 VT100 状态机，不是行式视图能表达的。
 */
public final class OxAnsiParser {

    private OxAnsiParser() {}

    /** ESC 字符。 */
    public static final char ESC = '\u001B';

    /** 默认前景（调用方给的颜色）。 */
    public static final int NO_COLOR = 0;

    /** 一段带样式的文本。 */
    public static final class Segment {
        /** 文本（不含转义码）。 */
        @NonNull public final String text;
        /** 前景色 ARGB；{@link #NO_COLOR} 表示用调用方的默认色。 */
        public final int fg;
        /** 背景色 ARGB；{@link #NO_COLOR} 表示透明。 */
        public final int bg;
        /** 粗体。 */
        public final boolean bold;
        /** 暗淡。 */
        public final boolean dim;
        /** 斜体。 */
        public final boolean italic;
        /** 下划线。 */
        public final boolean underline;
        /** 反显（前景背景互换）。 */
        public final boolean reverse;

        Segment(@NonNull String text, int fg, int bg,
                boolean bold, boolean dim, boolean italic,
                boolean underline, boolean reverse) {
            this.text = text;
            this.fg = fg;
            this.bg = bg;
            this.bold = bold;
            this.dim = dim;
            this.italic = italic;
            this.underline = underline;
            this.reverse = reverse;
        }

        /** 有样式吗（不含默认）。 */
        public boolean styled() {
            return fg != NO_COLOR || bg != NO_COLOR
                    || bold || dim || italic || underline || reverse;
        }

        @NonNull
        @Override
        public String toString() {
            StringBuilder sb = new StringBuilder("Segment{");
            if (fg != NO_COLOR) sb.append("fg=").append(String.format("%08X", fg)).append(' ');
            if (bg != NO_COLOR) sb.append("bg=").append(String.format("%08X", bg)).append(' ');
            if (bold) sb.append("bold ");
            if (dim) sb.append("dim ");
            if (italic) sb.append("italic ");
            if (underline) sb.append("underline ");
            if (reverse) sb.append("reverse ");
            sb.append('"').append(text).append("\"}");
            return sb.toString();
        }
    }

    /** 解析状态。 */
    private static final class State {
        int fg = NO_COLOR;
        int bg = NO_COLOR;
        boolean bold, dim, italic, underline, reverse;

        void reset() {
            fg = NO_COLOR;
            bg = NO_COLOR;
            bold = dim = italic = underline = reverse = false;
        }

        @NonNull
        Segment make(@NonNull String text) {
            return new Segment(text, fg, bg, bold, dim, italic, underline, reverse);
        }
    }

    /**
     * 解析一行文本。
     *
     * @param line 原始文本（可能含 ANSI 转义码）
     * @return 段列表；没有转义码时返回单个段
     */
    @NonNull
    public static List<Segment> parse(@Nullable String line) {
        if (line == null || line.isEmpty()) {
            return Collections.emptyList();
        }
        List<Segment> out = new ArrayList<>();
        State st = new State();
        StringBuilder buf = new StringBuilder();
        int i = 0;
        int n = line.length();

        while (i < n) {
            char c = line.charAt(i);
            if (c != ESC) {
                buf.append(c);
                i++;
                continue;
            }
            // ESC 开始
            if (i + 1 >= n) {
                // 孤立 ESC，丢掉
                i++;
                continue;
            }
            char next = line.charAt(i + 1);
            if (next == '[') {
                // CSI: ESC [ params final
                int j = i + 2;
                while (j < n && !isFinal(line.charAt(j))) j++;
                if (j >= n) {
                    // 未闭合，丢掉剩余
                    break;
                }
                char fin = line.charAt(j);
                String params = line.substring(i + 2, j);
                if (fin == 'm') {
                    // SGR：先 flush 当前缓冲
                    if (buf.length() > 0) {
                        out.add(st.make(buf.toString()));
                        buf.setLength(0);
                    }
                    applySgr(st, params);
                }
                // 其他 CSI（光标移动 / 清屏 / 擦除）直接丢掉
                i = j + 1;
            } else if (next == ']') {
                // OSC: ESC ] ... BEL 或 ESC \
                int j = i + 2;
                while (j < n) {
                    char cc = line.charAt(j);
                    if (cc == '\u0007') { j++; break; }
                    if (cc == ESC && j + 1 < n && line.charAt(j + 1) == '\\') { j += 2; break; }
                    j++;
                }
                i = j;
            } else {
                // 其他 ESC 序列（如 ESC ( B 字符集），跳 2 字符
                i += 2;
            }
        }
        if (buf.length() > 0) {
            out.add(st.make(buf.toString()));
        }
        // 全空时给一个空段，让调用方知道「这行是空的但确实有一行」
        if (out.isEmpty()) {
            out.add(st.make(""));
        }
        return out;
    }

    /** CSI 的终止字符：@ 到 ~ 之间的字母。 */
    private static boolean isFinal(char c) {
        return c >= '@' && c <= '~';
    }

    /** 应用 SGR 参数。 */
    private static void applySgr(@NonNull State st, @NonNull String params) {
        if (params.isEmpty()) {
            st.reset();
            return;
        }
        String[] parts = params.split(";");
        int idx = 0;
        while (idx < parts.length) {
            String p = parts[idx].trim();
            int code;
            try {
                code = p.isEmpty() ? 0 : Integer.parseInt(p);
            } catch (NumberFormatException e) {
                idx++;
                continue;
            }
            if (code == 0) {
                st.reset();
            } else if (code == 1) {
                st.bold = true;
            } else if (code == 2) {
                st.dim = true;
            } else if (code == 3) {
                st.italic = true;
            } else if (code == 4) {
                st.underline = true;
            } else if (code == 7) {
                st.reverse = true;
            } else if (code == 22) {
                st.bold = false;
                st.dim = false;
            } else if (code == 23) {
                st.italic = false;
            } else if (code == 24) {
                st.underline = false;
            } else if (code == 27) {
                st.reverse = false;
            } else if (code >= 30 && code <= 37) {
                st.fg = basicColor(code - 30, false);
            } else if (code == 39) {
                st.fg = NO_COLOR;
            } else if (code >= 40 && code <= 47) {
                st.bg = basicColor(code - 40, false);
            } else if (code == 49) {
                st.bg = NO_COLOR;
            } else if (code >= 90 && code <= 97) {
                st.fg = basicColor(code - 90, true);
            } else if (code >= 100 && code <= 107) {
                st.bg = basicColor(code - 100, true);
            } else if (code == 38 || code == 48) {
                // 扩展色：38;5;N 或 38;2;R;G;B
                int consumed = applyExtended(st, parts, idx, code == 38);
                idx += consumed;
            }
            idx++;
        }
    }

    /**
     * 应用扩展色。
     *
     * @return 消耗了几个参数（含 code 本身）
     */
    private static int applyExtended(@NonNull State st, @NonNull String[] parts,
                                     int idx, boolean isFg) {
        if (idx + 1 >= parts.length) return 1;
        int mode;
        try {
            mode = Integer.parseInt(parts[idx + 1].trim());
        } catch (NumberFormatException e) {
            return 1;
        }
        if (mode == 5) {
            // 256 色
            if (idx + 2 >= parts.length) return 2;
            int n;
            try {
                n = Integer.parseInt(parts[idx + 2].trim());
            } catch (NumberFormatException e) {
                return 2;
            }
            int color = color256(n);
            if (isFg) st.fg = color; else st.bg = color;
            return 3;
        }
        if (mode == 2) {
            // 真彩
            if (idx + 4 >= parts.length) return 2;
            int r, g, b;
            try {
                r = clamp255(Integer.parseInt(parts[idx + 2].trim()));
                g = clamp255(Integer.parseInt(parts[idx + 3].trim()));
                b = clamp255(Integer.parseInt(parts[idx + 4].trim()));
            } catch (NumberFormatException e) {
                return 2;
            }
            int color = 0xFF000000 | (r << 16) | (g << 8) | b;
            if (isFg) st.fg = color; else st.bg = color;
            return 5;
        }
        return 2;
    }

    private static int clamp255(int v) {
        return Math.max(0, Math.min(255, v));
    }

    /** 16 色基础调色板（Windows Terminal 默认，深色底可读）。 */
    private static final int[] BASIC_DARK = {
            0xFF0C0C0C, 0xFFC50F1F, 0xFF13A10E, 0xFFC19C00,
            0xFF0037DA, 0xFF881798, 0xFF3A96DD, 0xFFCCCCCC,
    };
    private static final int[] BASIC_BRIGHT = {
            0xFF767676, 0xFFE74856, 0xFF16C60C, 0xFFF9F1A5,
            0xFF3B78FF, 0xFFB4009E, 0xFF61D6D6, 0xFFF2F2F2,
    };

    /** 基础 16 色。 */
    public static int basicColor(int idx, boolean bright) {
        int[] table = bright ? BASIC_BRIGHT : BASIC_DARK;
        if (idx < 0 || idx >= table.length) return NO_COLOR;
        return table[idx];
    }

    /**
     * 256 色调色板。
     *
     * <p>0-15 基础色，16-231 6×6×6 立方，232-255 灰阶。
     */
    public static int color256(int n) {
        n = Math.max(0, Math.min(255, n));
        if (n < 8) return BASIC_DARK[n];
        if (n < 16) return BASIC_BRIGHT[n - 8];
        if (n < 232) {
            int i = n - 16;
            int r = i / 36;
            int g = (i % 36) / 6;
            int b = i % 6;
            int[] steps = {0, 95, 135, 175, 215, 255};
            return 0xFF000000 | (steps[r] << 16) | (steps[g] << 8) | steps[b];
        }
        int gray = 8 + (n - 232) * 10;
        return 0xFF000000 | (gray << 16) | (gray << 8) | gray;
    }

    /** 剥掉所有 ANSI 转义码，只留纯文本。 */
    @NonNull
    public static String strip(@Nullable String line) {
        List<Segment> segs = parse(line);
        StringBuilder sb = new StringBuilder();
        for (Segment s : segs) sb.append(s.text);
        return sb.toString();
    }

    /** 这行含 ANSI 转义码吗。 */
    public static boolean hasAnsi(@Nullable String line) {
        return line != null && line.indexOf(ESC) >= 0;
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return "ANSI 解析：SGR 前景/背景/粗体/暗淡/斜体/下划线/反显，"
                + "支持 256 色（38;5;N）和真彩（38;2;R;G;B）。"
                + "光标移动、清屏这类 CSI 序列直接剥离——行式视图表达不了。";
    }
}
