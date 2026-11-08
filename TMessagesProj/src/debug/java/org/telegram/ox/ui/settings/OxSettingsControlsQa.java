package org.telegram.ox.ui.settings;

import android.content.Context;
import android.view.View;

/** Real L3 builders, local text only; no callback writes business data. */
public final class OxSettingsControlsQa {
    public static View[] build(Context context) {
        return new View[]{OxRows.primaryButton(context,"保存改版",()->{}),
                OxPages.button(context,"新建工作流",()->{}),
                OxPages.field(context,"服务器名称","服务器名称",false),
                OxPages.field(context,"提示词","正文第一行\n正文最后一行",true)};
    }
}
