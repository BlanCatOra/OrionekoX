package org.telegram.ox.ui.chat;

import static org.junit.Assert.assertEquals;

import org.junit.Test;

/**
 * 粘贴结果的分类（H03）。
 *
 * <p>H03 要求「粘贴确实读取并输入剪贴板，区分读取受限、内容为空与
 * 执行失败」。
 *
 * <p>真机上验不了这五种情况：长按输入框会被 Gboard 的语言切换菜单
 * 截获，adb 的 motionevent 也触发不了长按。所以把分类逻辑抽成静态
 * 方法，用单测钉住——每种输入对应哪种提示，不能混。
 */
public class PasteClassificationTest {

    /** 拿到文字 → OK，可以插入。 */
    @Test
    public void textIsOk() {
        assertEquals(OxChatView.PasteOutcome.OK,
                OxChatView.classifyPaste(Boolean.TRUE, "hello", false));
    }

    /** hasPrimaryClip 抛异常 → READ_FAILED（读取失败，不是空）。 */
    @Test
    public void hasClipThrowsIsReadFailed() {
        assertEquals(OxChatView.PasteOutcome.READ_FAILED,
                OxChatView.classifyPaste(null, null, false));
    }

    /** hasPrimaryClip 返回 false → EMPTY（剪贴板是空的）。 */
    @Test
    public void noClipIsEmpty() {
        assertEquals(OxChatView.PasteOutcome.EMPTY,
                OxChatView.classifyPaste(Boolean.FALSE, null, false));
    }

    /** getPrimaryClip 抛异常 → RESTRICTED（Android 12+ 受限，不是空）。 */
    @Test
    public void getClipThrowsIsRestricted() {
        assertEquals(OxChatView.PasteOutcome.RESTRICTED,
                OxChatView.classifyPaste(Boolean.TRUE, null, true));
    }

    /** 有内容但取不到文字 → NOT_TEXT（图片等非文本）。 */
    @Test
    public void nullTextIsNotText() {
        assertEquals(OxChatView.PasteOutcome.NOT_TEXT,
                OxChatView.classifyPaste(Boolean.TRUE, null, false));
    }

    /** 空字符串也算非文本——粘贴空串没有意义。 */
    @Test
    public void emptyTextIsNotText() {
        assertEquals(OxChatView.PasteOutcome.NOT_TEXT,
                OxChatView.classifyPaste(Boolean.TRUE, "", false));
    }

    /**
     * 五种情况互不相同——这是「区分」的字面要求。
     *
     * <p>如果将来有人把两个分支合并成一个，这个断言会失败。
     */
    @Test
    public void fiveOutcomesAreDistinct() {
        OxChatView.PasteOutcome[] all = {
                OxChatView.classifyPaste(Boolean.TRUE, "x", false),   // OK
                OxChatView.classifyPaste(null, null, false),          // READ_FAILED
                OxChatView.classifyPaste(Boolean.FALSE, null, false), // EMPTY
                OxChatView.classifyPaste(Boolean.TRUE, null, true),   // RESTRICTED
                OxChatView.classifyPaste(Boolean.TRUE, null, false),  // NOT_TEXT
        };
        for (int i = 0; i < all.length; i++) {
            for (int j = i + 1; j < all.length; j++) {
                if (all[i] == all[j]) {
                    throw new AssertionError("第 " + i + " 和第 " + j + " 种情况混了：" + all[i]);
                }
            }
        }
    }

    /** 长文本也能正常分类（不因长度截断或误判）。 */
    @Test
    public void longTextIsOk() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 5000; i++) sb.append('字');
        assertEquals(OxChatView.PasteOutcome.OK,
                OxChatView.classifyPaste(Boolean.TRUE, sb.toString(), false));
    }
}
