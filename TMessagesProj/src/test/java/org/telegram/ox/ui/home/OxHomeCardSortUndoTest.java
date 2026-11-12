package org.telegram.ox.ui.home;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

import static org.junit.Assert.*;

/**
 * M3.3：拖拽落位后的撤销契约。
 *
 * <p>这些是源码契约检查（本仓库 UI 层单测的既有做法）：落盘之后必须给出撤销入口，
 * 且撤销必须同时恢复界面和存储，不能只改内存。
 */
public class OxHomeCardSortUndoTest {

    private static String view() {
        for (String base : new String[]{"", "../", "../../"}) {
            try {
                return new String(Files.readAllBytes(Paths.get(base
                        + "TMessagesProj/src/main/java/org/telegram/ox/ui/home/OxHomeView.java")),
                        StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        return "";
    }

    @Test public void dropOffersUndoAfterPersistingOrder() {
        String s = view();
        assertFalse("读不到 OxHomeView.java", s.isEmpty());
        int persist = s.indexOf("persistOrder();\n                    // M3.3");
        assertTrue("落盘后必须给出撤销机会", persist > 0);
        assertTrue("撤销要带上拖拽前的快照",
                s.contains("if (before != null) offerOrderUndo(before);"));
    }

    @Test public void undoRestoresAndPersists() {
        String s = view();
        int start = s.indexOf("private void offerOrderUndo(");
        assertTrue("缺少撤销实现", start > 0);
        int end = s.indexOf("把当前卡片顺序写盘", start);
        String body = s.substring(start, end > 0 ? end : s.length());
        assertTrue("撤销必须恢复快照", body.contains("restoreSnapshot(snapshot)"));
        assertTrue("撤销必须重建视图", body.contains("rebuildCards()"));
        assertTrue("撤销必须同步落盘，避免下次启动又变回来",
                body.contains("persistOrder()"));
        assertTrue("撤销入口文案", body.contains("\"撤销\""));
    }

    @Test public void cancelDuringDragStillRestores() {
        String s = view();
        // 拖到一半松手/取消：cancelDrag(true) 恢复快照，不能被新逻辑覆盖掉。
        assertTrue(s.contains("if(restore&&dragId!=null){restoreSnapshot(dragBefore);cards.setOrder(cardData);}"));
    }
}
