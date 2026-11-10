package org.telegram.ox.ui.chat;

import org.junit.Test;

import java.util.HashSet;
import java.util.Set;

import static org.junit.Assert.*;

/**
 * URI 共享租约的引用计数（D04.3）。
 *
 * <p>核心语义：多个 import 可以共享同一个 URI 的读权限，只有<b>最后一个
 * 持有者</b>释放时才真正 {@code releasePersistableUriPermission}。提前释放
 * 会让还在用的 import 失去权限；永不释放会泄漏 grant。
 *
 * <p>acquire/release 依赖 ContentResolver 和 Uri，纯 JVM 跑不了，
 * 所以把「什么时候该真正释放」抽成 {@link OxAttachmentGrant#lastHolder}。
 */
public class OxAttachmentGrantTest {

    private static Set<String> holders(String... ids) {
        Set<String> s = new HashSet<>();
        for (String id : ids) s.add(id);
        return s;
    }

    /** 只有一个持有者：释放它就是最后一个，该真正释放。 */
    @Test public void singleHolderIsLast() {
        Set<String> s = holders("a");
        assertTrue("唯一持有者释放后应返回 true", OxAttachmentGrant.lastHolder(s, "a"));
        assertTrue("集合应空", s.isEmpty());
    }

    /** 两个持有者：先释放的不是最后一个。 */
    @Test public void firstOfTwoIsNotLast() {
        Set<String> s = holders("a", "b");
        assertFalse("先释放的不该是最后一个", OxAttachmentGrant.lastHolder(s, "a"));
        assertEquals("还剩一个", 1, s.size());
        assertTrue("b 还在", s.contains("b"));
    }

    /** 两个持有者：后释放的才是最后一个。 */
    @Test public void secondOfTwoIsLast() {
        Set<String> s = holders("a", "b");
        OxAttachmentGrant.lastHolder(s, "a");
        assertTrue("后释放的应是最后一个", OxAttachmentGrant.lastHolder(s, "b"));
        assertTrue("集合应空", s.isEmpty());
    }

    /** 三个持有者：前两个都不是最后一个，第三个才是。 */
    @Test public void thirdOfThreeIsLast() {
        Set<String> s = holders("a", "b", "c");
        assertFalse(OxAttachmentGrant.lastHolder(s, "a"));
        assertFalse(OxAttachmentGrant.lastHolder(s, "b"));
        assertTrue(OxAttachmentGrant.lastHolder(s, "c"));
        assertTrue(s.isEmpty());
    }

    /** 重复释放同一个 id：第二次不该再返回 true（幂等）。 */
    @Test public void releasingTwiceIsIdempotent() {
        Set<String> s = holders("a", "b");
        assertFalse("第一次释放 a 不是最后", OxAttachmentGrant.lastHolder(s, "a"));
        assertFalse("再释放 a 仍不是最后（b 还在）", OxAttachmentGrant.lastHolder(s, "a"));
        assertEquals("b 应还在", 1, s.size());
    }

    /** 释放不存在的 id：不影响其他持有者。 */
    @Test public void releasingUnknownIdDoesNotAffectOthers() {
        Set<String> s = holders("a");
        assertFalse("释放不存在的 id 不该返回 true", OxAttachmentGrant.lastHolder(s, "zzz"));
        assertEquals("a 应还在", 1, s.size());
        assertTrue(s.contains("a"));
    }

    /** 空集合释放：返回 true（集合本来就空）。 */
    @Test public void emptySetIsLastByDefinition() {
        Set<String> s = new HashSet<>();
        assertTrue("空集合释放后仍空，返回 true", OxAttachmentGrant.lastHolder(s, "a"));
    }

    /**
     * 模拟真实场景：两个 import 共享同一 URI，第一个取消，第二个完成。
     *
     * <p>第一个取消时不该释放 grant（第二个还在用），第二个完成时才释放。
     */
    @Test public void twoImportsSharingOneUriReleaseOnlyAtEnd() {
        Set<String> s = new HashSet<>();
        s.add("import-1");
        s.add("import-2");

        // import-1 取消
        assertFalse("import-1 取消时 grant 应保留", OxAttachmentGrant.lastHolder(s, "import-1"));
        assertEquals("import-2 应仍持有", 1, s.size());

        // import-2 完成
        assertTrue("import-2 完成时才真正释放", OxAttachmentGrant.lastHolder(s, "import-2"));
        assertTrue(s.isEmpty());
    }

    /** 持有者集合大小随 acquire/release 正确增减。 */
    @Test public void holderCountTracksAcquireAndRelease() {
        Set<String> s = new HashSet<>();
        for (int i = 0; i < 5; i++) s.add("h" + i);
        assertEquals(5, s.size());
        for (int i = 0; i < 4; i++) {
            assertFalse("第 " + i + " 个不是最后", OxAttachmentGrant.lastHolder(s, "h" + i));
            assertEquals("剩 " + (4 - i), 4 - i, s.size());
        }
        assertTrue("第 5 个是最后", OxAttachmentGrant.lastHolder(s, "h4"));
        assertTrue(s.isEmpty());
    }
}
