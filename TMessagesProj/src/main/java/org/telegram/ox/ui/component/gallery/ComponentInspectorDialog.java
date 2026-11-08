package org.telegram.ox.ui.component.gallery;

import android.content.Context;
import android.view.View;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;

/**
 * 把 {@link ComponentInspector} 的结果弹出来。
 *
 * <p>{@code ComponentInspector}（69 行）遍历整棵 View 树，收集所有带
 * {@code ox_component} tag 的组件，输出 id / 变体 / 坐标 / 尺寸的 JSON。
 * 它是 C3「点哪改哪」与 DIY 覆盖率统计的数据来源，但原来没有任何 UI 入口，
 * 只能靠单元测试调它。这里补一个按钮，把 JSON 直接显示出来。
 */
public final class ComponentInspectorDialog {

    /** 最多显示多少字符，超了截断（JSON 可能上万字符）。 */
    private static final int MAX_CHARS = 6000;

    private ComponentInspectorDialog() {
    }

    /** 导出并显示。 */
    public static void show(@NonNull Context context, @Nullable View root) {
        if (root == null) return;
        if (!(context instanceof android.app.Activity)) return;
        android.app.Activity activity = (android.app.Activity) context;

        String body;
        try {
            JSONArray arr = ComponentInspector.export(root);
            String json = arr.toString(2);
            body = arr.length() + " 个组件\n\n"
                    + (json.length() > MAX_CHARS
                            ? json.substring(0, MAX_CHARS)
                                    + "\n\n…（已截断，完整 " + json.length() + " 字符）"
                            : json);
        } catch (Throwable t) {
            body = "导出失败：" + t.getMessage();
        }
        org.telegram.ox.ui.component.OxDialog.alert(activity, "组件自省", body);
    }
}
