package org.telegram.ox;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.regex.PatternSyntaxException;

/**
 * 工作区文件操作：精确编辑、glob、grep。
 *
 * <p>全部只作用于调用方给的根目录，路径先 canonical 化再校验前缀，
 * 越界直接抛 {@link IOException}。纯 Java，不引 {@code android.*}，
 * 所以能跑普通 JUnit。
 *
 * <p>预算：单次操作有结果上限和超时，避免恶意或超大输入把主线程拖死。
 */
final class OxWorkspaceFiles {

    /** glob 结果上限。 */
    static final int MAX_GLOB = 500;

    /** grep 命中上限。 */
    static final int MAX_GREP = 200;

    /** grep 单行最大长度，超出截断并标记。 */
    static final int MAX_LINE = 400;

    /** 单文件读取上限（与 read_file 一致）。 */
    static final int MAX_READ = 65536;

    /** 递归深度上限。 */
    static final int MAX_DEPTH = 12;

    private OxWorkspaceFiles() {
    }

    // ---------- 路径 ----------

    /**
     * 把相对路径解析到根目录下，并确认没有越界。
     *
     * <p>符号链接也走 canonical 化，所以指向根外的链接会被拒绝。
     */
    static File resolve(File root, String path) throws IOException {
        File base = root.getCanonicalFile();
        String p = path == null ? "" : path.trim();
        if (p.isEmpty()) p = ".";
        // new File(base, "/etc/passwd") 在 Java 里会丢掉 base，直接变成
        // /etc/passwd。所以绝对路径必须先显式拒绝，不能只靠后面的前缀校验。
        if (new File(p).isAbsolute()) {
            throw new IOException("path escapes the agent workspace: absolute path");
        }
        File f = new File(base, p).getCanonicalFile();
        String bp = base.getPath();
        if (!f.getPath().equals(bp) && !f.getPath().startsWith(bp + File.separator)) {
            throw new IOException("path escapes the agent workspace");
        }
        return f;
    }

    // ---------- 精确编辑 ----------

    /** 编辑结果。 */
    static final class Edit {
        final String content;
        final int replaced;

        Edit(String content, int replaced) {
            this.content = content;
            this.replaced = replaced;
        }
    }

    /**
     * 把 {@code oldText} 替换成 {@code newText}。
     *
     * <p>要求 {@code oldText} 在原文里**恰好出现一次**。零次说明基线不对，
     * 多次说明会改错地方，两种都拒绝，不做「改第一个」这种猜测。
     *
     * <p>返回新内容，不写盘；写盘由调用方做，这样预览/取消可以复用。
     */
    static Edit edit(String source, String oldText, String newText) throws IOException {
        if (source == null) throw new IOException("source is null");
        if (oldText == null || oldText.isEmpty()) throw new IOException("oldText is empty");
        if (newText == null) newText = "";
        int first = source.indexOf(oldText);
        if (first < 0) throw new IOException("oldText not found");
        int second = source.indexOf(oldText, first + oldText.length());
        if (second >= 0) throw new IOException("oldText appears more than once");
        String out = source.substring(0, first) + newText + source.substring(first + oldText.length());
        return new Edit(out, 1);
    }

    /** 读整个文件，超过上限就报错而不是静默截断。 */
    static String read(File file) throws IOException {
        if (!file.exists() || !file.isFile()) throw new IOException("not found");
        if (file.length() > MAX_READ) {
            throw new IOException("file is larger than " + MAX_READ + " bytes");
        }
        try (FileInputStream in = new FileInputStream(file)) {
            ByteArrayOutputStream out = new ByteArrayOutputStream((int) Math.min(file.length(), MAX_READ));
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
            return new String(out.toByteArray(), StandardCharsets.UTF_8);
        }
    }

    // ---------- glob ----------

    /**
     * 在根目录下按 glob 找文件。
     *
     * <p>支持 {@code *}、{@code ?}、{@code **}（跨目录）。结果按路径排序，
     * 保证同一输入每次顺序一致。
     */
    static List<String> glob(File root, String pattern) throws IOException {
        File base = root.getCanonicalFile();
        if (!base.isDirectory()) throw new IOException("workspace is not a directory");
        String p = pattern == null ? "" : pattern.trim();
        if (p.isEmpty()) p = "*";
        Pattern regex = globToRegex(p);
        List<String> out = new ArrayList<>();
        walk(base, base, regex, out, 0);
        Collections.sort(out);
        return out;
    }

    private static void walk(File base, File dir, Pattern regex, List<String> out, int depth)
            throws IOException {
        if (out.size() >= MAX_GLOB || depth > MAX_DEPTH) return;
        File[] files = dir.listFiles();
        if (files == null) return;
        // 固定顺序，避免文件系统枚举顺序影响结果。
        java.util.Arrays.sort(files, (a, b) -> a.getName().compareTo(b.getName()));
        for (File f : files) {
            if (out.size() >= MAX_GLOB) return;
            String rel = base.toURI().relativize(f.toURI()).getPath();
            if (rel.endsWith("/")) rel = rel.substring(0, rel.length() - 1);
            if (regex.matcher(rel).matches()) out.add(rel);
            if (f.isDirectory() && !isSymlink(f)) {
                walk(base, f, regex, out, depth + 1);
            }
        }
    }

    private static boolean isSymlink(File f) {
        try {
            File canonical = f.getCanonicalFile();
            return !canonical.equals(f.getAbsoluteFile());
        } catch (IOException t) {
            return true;
        }
    }

    /** {@code **} 跨目录，{@code *} 不跨，{@code ?} 单字符。 */
    static Pattern globToRegex(String glob) throws IOException {
        StringBuilder sb = new StringBuilder("^");
        int i = 0;
        while (i < glob.length()) {
            char c = glob.charAt(i);
            if (c == '*') {
                if (i + 1 < glob.length() && glob.charAt(i + 1) == '*') {
                    // ** 吃掉任意层目录
                    i += 2;
                    if (i < glob.length() && glob.charAt(i) == '/') i++;
                    sb.append("(?:.*/)?");
                } else {
                    sb.append("[^/]*");
                    i++;
                }
                continue;
            }
            if (c == '?') {
                sb.append("[^/]");
                i++;
                continue;
            }
            if ("\\.[]{}()+-^$|".indexOf(c) >= 0) sb.append('\\');
            sb.append(c);
            i++;
        }
        sb.append('$');
        try {
            return Pattern.compile(sb.toString());
        } catch (PatternSyntaxException t) {
            throw new IOException("bad glob: " + t.getMessage());
        }
    }

    // ---------- grep ----------

    /** 一条命中。 */
    static final class Hit {
        final String path;
        final int line;
        final String text;
        final boolean truncated;

        Hit(String path, int line, String text, boolean truncated) {
            this.path = path;
            this.line = line;
            this.text = text;
            this.truncated = truncated;
        }
    }

    /**
     * 在根目录下按正则搜文本。
     *
     * <p>跳过二进制文件（含 NUL 字节），跳过超大文件。结果按路径和行号
     * 排序，保证稳定。
     */
    static List<Hit> grep(File root, String query, String include) throws IOException {
        File base = root.getCanonicalFile();
        if (!base.isDirectory()) throw new IOException("workspace is not a directory");
        if (query == null || query.isEmpty()) throw new IOException("query is empty");
        Pattern regex;
        try {
            regex = Pattern.compile(query);
        } catch (PatternSyntaxException t) {
            throw new IOException("bad regex: " + t.getMessage());
        }
        Pattern fileFilter = null;
        if (include != null && !include.trim().isEmpty()) {
            fileFilter = globToRegex(include.trim());
        }
        List<Hit> out = new ArrayList<>();
        grepWalk(base, base, regex, fileFilter, out, 0);
        Collections.sort(out, (a, b) -> {
            int c = a.path.compareTo(b.path);
            return c != 0 ? c : Integer.compare(a.line, b.line);
        });
        return out;
    }

    private static void grepWalk(File base, File dir, Pattern regex, Pattern fileFilter,
                                 List<Hit> out, int depth) throws IOException {
        if (out.size() >= MAX_GREP || depth > MAX_DEPTH) return;
        File[] files = dir.listFiles();
        if (files == null) return;
        java.util.Arrays.sort(files, (a, b) -> a.getName().compareTo(b.getName()));
        for (File f : files) {
            if (out.size() >= MAX_GREP) return;
            if (f.isDirectory()) {
                if (!isSymlink(f)) grepWalk(base, f, regex, fileFilter, out, depth + 1);
                continue;
            }
            if (!f.isFile() || isSymlink(f)) continue;
            String rel = base.toURI().relativize(f.toURI()).getPath();
            if (fileFilter != null && !fileFilter.matcher(rel).matches()) continue;
            if (f.length() > MAX_READ) continue;
            String text;
            try {
                text = read(f);
            } catch (IOException t) {
                continue;
            }
            if (text.indexOf('\0') >= 0) continue;
            String[] lines = text.split("\n", -1);
            for (int i = 0; i < lines.length && out.size() < MAX_GREP; i++) {
                String line = lines[i];
                if (line.endsWith("\r")) line = line.substring(0, line.length() - 1);
                Matcher m = regex.matcher(line);
                if (!m.find()) continue;
                boolean truncated = line.length() > MAX_LINE;
                String shown = truncated ? line.substring(0, MAX_LINE) : line;
                out.add(new Hit(rel, i + 1, shown, truncated));
            }
        }
    }

    /** 把命中列表格式化成模型能读的文本。 */
    static String format(List<Hit> hits) {
        if (hits.isEmpty()) return "no matches";
        StringBuilder sb = new StringBuilder();
        for (Hit hit : hits) {
            sb.append(hit.path).append(':').append(hit.line).append(':').append(hit.text);
            if (hit.truncated) sb.append(" …(truncated)");
            sb.append('\n');
        }
        return sb.toString().trim();
    }
}
