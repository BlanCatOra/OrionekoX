package org.telegram.ox.ui.agents;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

import static org.junit.Assert.*;

/** M3.7：新建 Agent 底部面板的契约。 */
public class OxAgentCreateSheetTest {

    private static String read(String rel) {
        for (String base : new String[]{"", "../", "../../"}) {
            try {
                return new String(Files.readAllBytes(Paths.get(base + rel)),
                        StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        return "";
    }

    private static final String J = "TMessagesProj/src/main/java/org/telegram/ox/";
    private static String sheet() { return read(J + "ui/agents/OxAgentCreateSheet.java"); }

    @Test public void bothEntriesShareTheSheet() {
        assertTrue("Agent 列表入口", read(J + "ui/agents/OxAgentListView.java")
                .contains("OxAgentCreateSheet.show(owner"));
        assertTrue("首页胶囊入口", read(J + "ui/home/OxHomeActivity.java")
                .contains("OxAgentCreateSheet.show(this"));
        assertFalse("列表入口不该再走旧输入框",
                read(J + "ui/agents/OxAgentListView.java").contains("OxDialog.prompt(owner,\"新建 Agent\""));
    }

    @Test public void sheetStartsAtPeekAndCanExpand() {
        String s = sheet();
        assertTrue("有 peek 比例", s.contains("PEEK_FRACTION = 0.46f"));
        assertTrue("有展开上限", s.contains("EXPANDED_FRACTION = 0.90f"));
        assertTrue("抓手可拖", s.contains("bindDrag(activity, panel, dialog, grabArea, peekH, expandedH)"));
        assertTrue("拖拽改变高度", s.contains("panel.getLayoutParams().height = next;"));
    }

    @Test public void draggingNeverCreates() {
        String s = sheet();
        int start = s.indexOf("private static void bindDrag(");
        String body = s.substring(start, Math.min(s.length(), start + 2600));
        assertFalse("拖拽处理里不能创建 Agent", body.contains("saveAgent("));
        assertFalse("拖拽处理里不能调用 onCreated", body.contains("onCreated.onCreated"));
    }

    @Test public void createButtonChecksSaveResult() {
        String s = sheet();
        int at = s.indexOf("create.setOnClickListener");
        assertTrue("找不到创建按钮的点击处理", at > 0);
        String body = s.substring(at, Math.min(s.length(), at + 2200));
        assertTrue("必须检查保存结果", body.contains("if (!OxAgentStore.saveAgent(created))"));
        assertTrue("失败提示重试", body.contains("创建失败，请重试"));
        assertTrue("只有成功才清草稿", body.indexOf("clearDraft") > body.indexOf("saveAgent"));
    }

    @Test public void unsavedDraftSurvivesDismiss() {
        String s = sheet();
        assertTrue("取消时保存草稿", s.contains("saveDraft(activity, name.getText().toString());"));
        assertTrue("返回/点遮罩保存草稿", s.contains("dialog.setOnCancelListener(d -> saveDraft("));
        assertTrue("拖拽关闭也保留草稿",
                s.contains("if (field != null) saveDraft(activity, field.getText().toString());"));
        assertTrue("打开时恢复草稿", s.contains("String draft = loadDraft(activity);"));
    }

    @Test public void imeIsRequestedAfterWindowShown() {
        String s = sheet();
        int show = s.indexOf("dialog.show();");
        int ime = s.indexOf("showSoftInput(name");
        assertTrue("先 show 再请求输入法", show > 0 && ime > show);
        assertTrue("用 postDelayed 等窗口拿到焦点", s.contains("name.postDelayed("));
        assertTrue("IME 调整布局而不是遮挡", s.contains("SOFT_INPUT_ADJUST_RESIZE"));
    }

    @Test public void grabAreaIsTouchableSoDragReceivesEvents() {
        // View 只有 clickable 才会把触摸交给 OnTouchListener。
        // M1.3 之后手柄区由 OxSheetChrome 统一构建，可点性通过 touchable=true 传入。
        assertTrue(sheet().contains("OxSheetChrome.handleArea("));
        assertTrue(sheet().contains("true);"));
        String chrome = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxSheetChrome.java");
        assertTrue("共享实现里必须设置 clickable",
                chrome.contains("area.setClickable(true);"));
    }
}
