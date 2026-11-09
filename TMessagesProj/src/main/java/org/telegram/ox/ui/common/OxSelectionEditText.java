package org.telegram.ox.ui.common;

import android.content.Context;
import android.widget.EditText;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * 带选区回调的 EditText（LB19）。
 *
 * <p>{@code TextView.OnSelectionChangedListener} 不是公开 API，
 * {@code setOnSelectionChangedListener} 在 SDK 里也找不到。唯一可靠的做法
 * 是重写 protected 的 {@link #onSelectionChanged(int, int)}——它在每次
 * 选区变化时被系统调用，包括拖手柄、双击选词、全选。
 *
 * <p>本类只多一个回调，不改任何原生行为：选区、复制、粘贴、手柄、
 * 上下文菜单全部照旧。
 */
public final class OxSelectionEditText extends EditText {

    /** 选区变化回调。 */
    public interface OnSelection {
        void onSelection(int selStart, int selEnd);
    }

    @Nullable private OnSelection listener;

    public OxSelectionEditText(@NonNull Context context) {
        super(context);
    }

    /** 设置回调。传 null 取消。 */
    public void setSelectionListener(@Nullable OnSelection next) {
        listener = next;
    }

    @Override
    protected void onSelectionChanged(int selStart, int selEnd) {
        super.onSelectionChanged(selStart, selEnd);
        if (listener != null) listener.onSelection(selStart, selEnd);
    }
}
