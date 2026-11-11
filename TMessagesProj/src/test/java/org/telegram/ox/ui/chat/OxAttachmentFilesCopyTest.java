package org.telegram.ox.ui.chat;

import org.telegram.ox.OxAttachmentFiles;

import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.IOException;
import java.io.InterruptedIOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;

import static org.junit.Assert.*;

/**
 * 附件副本的原子写入（D04.2）。
 *
 * <p>四条硬要求：
 * <ul>
 *   <li>写 {@code .part} 再 rename——中途失败不能留下半个文件冒充完整副本</li>
 *   <li>失败时删掉 {@code .part}，不留垃圾</li>
 *   <li>超限在写之前就拒绝，不能先写一半再报错</li>
 *   <li>取消（线程中断）抛 {@link InterruptedIOException}，不是静默成功</li>
 * </ul>
 */
public class OxAttachmentFilesCopyTest {

    @Rule public TemporaryFolder tmp = new TemporaryFolder();

    private static ByteArrayInputStream bytes(String s) {
        return new ByteArrayInputStream(s.getBytes(StandardCharsets.UTF_8));
    }

    /** 正常复制：内容一致，文件名带 UUID 前缀 + 安全化后的原名。 */
    @Test public void copiesContentWithUuidPrefixedName() throws IOException {
        File dir = tmp.newFolder("attachments");
        File out = OxAttachmentFiles.copy(bytes("hello"), dir, "note.txt", 1024);
        assertTrue(out.isFile());
        assertEquals("hello", new String(Files.readAllBytes(out.toPath()), StandardCharsets.UTF_8));
        assertTrue("文件名应带 UUID 前缀", out.getName().endsWith("_note.txt"));
        assertTrue("前缀应是 UUID 长度 36", out.getName().length() > 36);
    }

    /** 复制后不留 .part 残留。 */
    @Test public void leavesNoPartialFileOnSuccess() throws IOException {
        File dir = tmp.newFolder("attachments");
        OxAttachmentFiles.copy(bytes("data"), dir, "a.bin", 1024);
        String[] names = dir.list();
        assertNotNull(names);
        for (String n : names) {
            assertFalse("不该留下 .part：" + n, n.endsWith(".part"));
        }
    }

    /** 超限：抛 IOException，且不留任何文件（连 .part 都没有）。 */
    @Test public void oversizeIsRejectedWithoutLeavingPartial() throws IOException {
        File dir = tmp.newFolder("attachments");
        byte[] big = new byte[2048];
        try {
            OxAttachmentFiles.copy(new ByteArrayInputStream(big), dir, "big.bin", 1024);
            fail("超限应抛 IOException");
        } catch (IOException expected) {
            assertTrue("错误信息应提到大小限制", expected.getMessage().contains("MB"));
        }
        String[] names = dir.list();
        assertNotNull(names);
        assertEquals("失败后目录应为空，实际 " + String.join(",", names), 0, names.length);
    }

    /** 空文件：抛 IOException，不留文件。 */
    @Test public void emptyInputIsRejected() throws IOException {
        File dir = tmp.newFolder("attachments");
        try {
            OxAttachmentFiles.copy(bytes(""), dir, "empty.txt", 1024);
            fail("空文件应抛 IOException");
        } catch (IOException expected) {
            assertTrue("错误信息应提到为空", expected.getMessage().contains("空"));
        }
        assertEquals(0, dir.list().length);
    }

    /** null 输入：抛 IOException，不 NPE。 */
    @Test public void nullInputIsRejectedAsIoException() throws IOException {
        File dir = tmp.newFolder("attachments");
        try {
            OxAttachmentFiles.copy(null, dir, "x.txt", 1024);
            fail("null 输入应抛 IOException");
        } catch (IOException expected) {
            assertTrue("错误信息应提到权限", expected.getMessage().contains("权限"));
        }
    }

    /** 线程中断：抛 InterruptedIOException，不留 .part。 */
    @Test public void interruptedReadThrowsAndCleansUp() throws IOException {
        File dir = tmp.newFolder("attachments");
        // 大一点，保证读循环里能检查到中断
        byte[] payload = new byte[200_000];
        Thread.currentThread().interrupt();
        try {
            OxAttachmentFiles.copy(new ByteArrayInputStream(payload), dir, "c.bin", 1_000_000);
            fail("中断应抛 InterruptedIOException");
        } catch (InterruptedIOException expected) {
            // 正确
        } finally {
            // 清掉中断标记，别影响后续测试
            Thread.interrupted();
        }
        String[] names = dir.list();
        assertNotNull(names);
        assertEquals("中断后目录应为空，实际 " + String.join(",", names), 0, names.length);
    }

    /** 目录不存在：自动创建。 */
    @Test public void createsMissingDirectory() throws IOException {
        File dir = new File(tmp.getRoot(), "a/b/c");
        assertFalse(dir.exists());
        File out = OxAttachmentFiles.copy(bytes("x"), dir, "n.txt", 1024);
        assertTrue("目录应被创建", dir.isDirectory());
        assertTrue(out.isFile());
    }

    /** 同名多次复制：UUID 前缀不同，不会互相覆盖。 */
    @Test public void sameNameTwiceDoesNotOverwrite() throws IOException {
        File dir = tmp.newFolder("attachments");
        File a = OxAttachmentFiles.copy(bytes("first"), dir, "same.txt", 1024);
        File b = OxAttachmentFiles.copy(bytes("second"), dir, "same.txt", 1024);
        assertNotEquals("两次复制应是不同文件", a.getName(), b.getName());
        assertEquals("first", new String(Files.readAllBytes(a.toPath()), StandardCharsets.UTF_8));
        assertEquals("second", new String(Files.readAllBytes(b.toPath()), StandardCharsets.UTF_8));
    }

    /** 恰好等于上限：允许。 */
    @Test public void exactlyAtLimitIsAllowed() throws IOException {
        File dir = tmp.newFolder("attachments");
        byte[] exact = new byte[1024];
        File out = OxAttachmentFiles.copy(new ByteArrayInputStream(exact), dir, "exact.bin", 1024);
        assertEquals(1024, out.length());
    }

    /** 上限 +1 字节：拒绝。 */
    @Test public void oneByteOverLimitIsRejected() throws IOException {
        File dir = tmp.newFolder("attachments");
        byte[] over = new byte[1025];
        try {
            OxAttachmentFiles.copy(new ByteArrayInputStream(over), dir, "over.bin", 1024);
            fail("超 1 字节也该拒绝");
        } catch (IOException expected) {
            // 正确
        }
        assertEquals(0, dir.list().length);
    }

    /** 危险文件名：磁盘名被安全化，路径分隔符进不来。 */
    @Test public void dangerousNameIsSanitizedOnDisk() throws IOException {
        File dir = tmp.newFolder("attachments");
        File out = OxAttachmentFiles.copy(bytes("x"), dir, "../../evil.txt", 1024);
        assertFalse("磁盘名不该含路径分隔符", out.getName().contains("/"));
        assertEquals("文件应落在指定目录里", dir.getCanonicalFile(),
                out.getCanonicalFile().getParentFile());
    }
}
