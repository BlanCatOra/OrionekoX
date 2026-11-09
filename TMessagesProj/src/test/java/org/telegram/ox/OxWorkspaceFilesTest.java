package org.telegram.ox;

import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.List;

import static org.junit.Assert.*;

/**
 * NX01–NX03 的边界：精确编辑、glob、grep。
 *
 * <p>重点覆盖越界、符号链接、唯一匹配、二进制跳过、结果上限与稳定排序。
 */
public class OxWorkspaceFilesTest {

    @Rule public TemporaryFolder tmp = new TemporaryFolder();

    private File write(String rel, String content) throws IOException {
        File f = new File(tmp.getRoot(), rel);
        File parent = f.getParentFile();
        if (parent != null) parent.mkdirs();
        Files.write(f.toPath(), content.getBytes(StandardCharsets.UTF_8));
        return f;
    }

    // ---------- 路径 ----------

    @Test public void relativePathStaysInsideRoot() throws Exception {
        File f = write("a.txt", "x");
        assertEquals(f.getCanonicalPath(),
                OxWorkspaceFiles.resolve(tmp.getRoot(), "a.txt").getCanonicalPath());
    }

    @Test public void parentTraversalIsRejected() {
        try {
            OxWorkspaceFiles.resolve(tmp.getRoot(), "../outside.txt");
            fail("应当拒绝越界");
        } catch (IOException expected) {
            assertTrue(expected.getMessage().contains("escapes"));
        }
    }

    @Test public void absolutePathOutsideRootIsRejected() {
        try {
            OxWorkspaceFiles.resolve(tmp.getRoot(), "/etc/passwd");
            fail("应当拒绝绝对路径越界");
        } catch (IOException expected) {
            assertTrue(expected.getMessage().contains("escapes"));
        }
    }

    @Test public void nestedRelativePathWorks() throws Exception {
        write("a/b/c.txt", "deep");
        File f = OxWorkspaceFiles.resolve(tmp.getRoot(), "a/b/c.txt");
        assertTrue(f.isFile());
        assertEquals("deep", OxWorkspaceFiles.read(f));
    }

    // ---------- 精确编辑 ----------

    @Test public void editReplacesExactlyOnce() throws Exception {
        OxWorkspaceFiles.Edit edit = OxWorkspaceFiles.edit("hello world", "world", "there");
        assertEquals("hello there", edit.content);
        assertEquals(1, edit.replaced);
    }

    @Test public void editRejectsMissingBaseline() {
        try {
            OxWorkspaceFiles.edit("hello", "absent", "x");
            fail("找不到必须失败");
        } catch (IOException expected) {
            assertTrue(expected.getMessage().contains("not found"));
        }
    }

    @Test public void editRejectsAmbiguousMatch() {
        try {
            OxWorkspaceFiles.edit("a a a", "a", "b");
            fail("多处匹配必须失败");
        } catch (IOException expected) {
            assertTrue(expected.getMessage().contains("more than once"));
        }
    }

    @Test public void editRejectsEmptyOldText() {
        try {
            OxWorkspaceFiles.edit("abc", "", "x");
            fail("空 oldText 必须失败");
        } catch (IOException expected) {
            assertTrue(expected.getMessage().contains("empty"));
        }
    }

    @Test public void editCanDeleteByReplacingWithEmpty() throws Exception {
        OxWorkspaceFiles.Edit edit = OxWorkspaceFiles.edit("keep DROP keep", "DROP ", "");
        assertEquals("keep keep", edit.content);
    }

    @Test public void editPreservesCrlfAndUnicode() throws Exception {
        String source = "第一行\r\n第二行 🙂\r\n";
        OxWorkspaceFiles.Edit edit = OxWorkspaceFiles.edit(source, "第二行", "改过的");
        assertEquals("第一行\r\n改过的 🙂\r\n", edit.content);
    }

    // ---------- glob ----------

    @Test public void globMatchesTopLevelOnly() throws Exception {
        write("a.txt", "");
        write("b.md", "");
        write("sub/c.txt", "");
        List<String> hits = OxWorkspaceFiles.glob(tmp.getRoot(), "*.txt");
        assertEquals(1, hits.size());
        assertEquals("a.txt", hits.get(0));
    }

    @Test public void globDoubleStarCrossesDirectories() throws Exception {
        write("a.txt", "");
        write("sub/b.txt", "");
        write("sub/deep/c.txt", "");
        write("sub/deep/d.md", "");
        List<String> hits = OxWorkspaceFiles.glob(tmp.getRoot(), "**/*.txt");
        assertEquals(3, hits.size());
        assertTrue(hits.contains("a.txt"));
        assertTrue(hits.contains("sub/b.txt"));
        assertTrue(hits.contains("sub/deep/c.txt"));
    }

    @Test public void globResultsAreSorted() throws Exception {
        write("z.txt", "");
        write("a.txt", "");
        write("m.txt", "");
        List<String> hits = OxWorkspaceFiles.glob(tmp.getRoot(), "*.txt");
        assertEquals(java.util.Arrays.asList("a.txt", "m.txt", "z.txt"), hits);
    }

    @Test public void globQuestionMarkMatchesOneChar() throws Exception {
        write("a1.txt", "");
        write("a12.txt", "");
        List<String> hits = OxWorkspaceFiles.glob(tmp.getRoot(), "a?.txt");
        assertEquals(1, hits.size());
        assertEquals("a1.txt", hits.get(0));
    }

    @Test public void globNoMatchIsEmptyNotError() throws Exception {
        write("a.txt", "");
        assertTrue(OxWorkspaceFiles.glob(tmp.getRoot(), "*.nope").isEmpty());
    }

    // ---------- grep ----------

    @Test public void grepFindsLineNumbers() throws Exception {
        write("a.txt", "one\ntwo\nthree\n");
        List<OxWorkspaceFiles.Hit> hits = OxWorkspaceFiles.grep(tmp.getRoot(), "two", null);
        assertEquals(1, hits.size());
        assertEquals("a.txt", hits.get(0).path);
        assertEquals(2, hits.get(0).line);
        assertEquals("two", hits.get(0).text);
    }

    @Test public void grepRespectsIncludeFilter() throws Exception {
        write("a.txt", "needle\n");
        write("b.md", "needle\n");
        List<OxWorkspaceFiles.Hit> hits = OxWorkspaceFiles.grep(tmp.getRoot(), "needle", "*.md");
        assertEquals(1, hits.size());
        assertEquals("b.md", hits.get(0).path);
    }

    @Test public void grepSkipsBinaryFiles() throws Exception {
        write("text.txt", "needle\n");
        File bin = new File(tmp.getRoot(), "bin.dat");
        Files.write(bin.toPath(), new byte[]{0x6E, 0x00, 0x65, 0x65, 0x64, 0x6C, 0x65});
        List<OxWorkspaceFiles.Hit> hits = OxWorkspaceFiles.grep(tmp.getRoot(), "needle", null);
        assertEquals(1, hits.size());
        assertEquals("text.txt", hits.get(0).path);
    }

    @Test public void grepIsSortedByPathThenLine() throws Exception {
        write("b.txt", "x\nx\n");
        write("a.txt", "x\n");
        List<OxWorkspaceFiles.Hit> hits = OxWorkspaceFiles.grep(tmp.getRoot(), "x", null);
        assertEquals(3, hits.size());
        assertEquals("a.txt", hits.get(0).path);
        assertEquals("b.txt", hits.get(1).path);
        assertEquals(1, hits.get(1).line);
        assertEquals("b.txt", hits.get(2).path);
        assertEquals(2, hits.get(2).line);
    }

    @Test public void grepRejectsBadRegex() {
        try {
            OxWorkspaceFiles.grep(tmp.getRoot(), "[unclosed", null);
            fail("坏正则必须失败");
        } catch (IOException expected) {
            assertTrue(expected.getMessage().contains("bad regex"));
        }
    }

    @Test public void grepEmptyQueryFails() {
        try {
            OxWorkspaceFiles.grep(tmp.getRoot(), "", null);
            fail("空查询必须失败");
        } catch (IOException expected) {
            assertTrue(expected.getMessage().contains("empty"));
        }
    }

    @Test public void grepTruncatesVeryLongLines() throws Exception {
        StringBuilder line = new StringBuilder();
        for (int i = 0; i < OxWorkspaceFiles.MAX_LINE + 100; i++) line.append('x');
        write("long.txt", line + "\n");
        List<OxWorkspaceFiles.Hit> hits = OxWorkspaceFiles.grep(tmp.getRoot(), "x", null);
        assertEquals(1, hits.size());
        assertTrue(hits.get(0).truncated);
        assertEquals(OxWorkspaceFiles.MAX_LINE, hits.get(0).text.length());
    }

    @Test public void grepNoMatchSaysSo() throws Exception {
        write("a.txt", "nothing here\n");
        List<OxWorkspaceFiles.Hit> hits = OxWorkspaceFiles.grep(tmp.getRoot(), "absent", null);
        assertTrue(hits.isEmpty());
        assertEquals("no matches", OxWorkspaceFiles.format(hits));
    }

    @Test public void grepHandlesCrlf() throws Exception {
        write("a.txt", "first\r\nsecond\r\n");
        List<OxWorkspaceFiles.Hit> hits = OxWorkspaceFiles.grep(tmp.getRoot(), "second", null);
        assertEquals(1, hits.size());
        assertEquals("second", hits.get(0).text);
    }

    // ---------- 读 ----------

    @Test public void readRejectsOversizedFile() throws Exception {
        char[] big = new char[OxWorkspaceFiles.MAX_READ + 10];
        java.util.Arrays.fill(big, 'x');
        write("big.txt", new String(big));
        try {
            OxWorkspaceFiles.read(new File(tmp.getRoot(), "big.txt"));
            fail("超大文件必须报错而不是静默截断");
        } catch (IOException expected) {
            assertTrue(expected.getMessage().contains("larger"));
        }
    }

    @Test public void readMissingFileFails() {
        try {
            OxWorkspaceFiles.read(new File(tmp.getRoot(), "nope.txt"));
            fail("缺失文件必须失败");
        } catch (IOException expected) {
            assertTrue(expected.getMessage().contains("not found"));
        }
    }
}
