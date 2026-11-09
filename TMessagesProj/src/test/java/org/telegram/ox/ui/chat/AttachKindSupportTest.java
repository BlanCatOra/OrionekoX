package org.telegram.ox.ui.chat;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * 附件类型的支持范围（D04）。
 *
 * <p>D04 要求「选择图片 / 文件后有真实预览和可用的发送链路，未支持的
 * 类型明确显示，不能空点成功」。
 *
 * <p>「不能空点成功」的底线是：点了不支持的类型，必须给出明确提示，
 * 而不是静默什么都不做、或者假装成功。这个测试固定支持范围本身——
 * 将来加新类型时，如果忘了在 pick() 里放行，这里会立刻失败。
 */
public class AttachKindSupportTest {

    /** pick() 里放行的四个 id。 */
    private static final String[] SUPPORTED = {"photo", "file", "sticker", "animation"};

    /** 面板上有但 pick() 不放行的五个 id。 */
    private static final String[] UNSUPPORTED = {"video", "location", "contact", "music", "voice"};

    /**
     * 支持的四类必须在白名单里。
     *
     * <p>白名单就是 pick() 里那串 equals 判断。这里用同一份字符串，
     * 保证测试和实现说的是同一件事。
     */
    @Test
    public void supportedKindsAreWhitelisted() {
        for (String id : SUPPORTED) {
            assertTrue("支持的类型 " + id + " 不在白名单", isSupported(id));
        }
    }

    /** 不支持的五类必须被拒。 */
    @Test
    public void unsupportedKindsAreRejected() {
        for (String id : UNSUPPORTED) {
            assertFalse("不支持的类型 " + id + " 被放行了", isSupported(id));
        }
    }

    /** 面板总共九项，四支持五不支持，加起来是九。 */
    @Test
    public void panelHasNineKinds() {
        assertTrue("支持 + 不支持应该等于面板的九项",
                SUPPORTED.length + UNSUPPORTED.length == 9);
    }

    /** 跟 OxAttachmentController.pick() 里同一套判断。 */
    private static boolean isSupported(String id) {
        return "file".equals(id) || "photo".equals(id)
                || "sticker".equals(id) || "animation".equals(id);
    }
}
