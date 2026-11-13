package org.telegram.ox;

import androidx.annotation.NonNull;

import java.util.List;
import java.util.function.Predicate;

/**
 * 在 {@code List} 上按条件删除元素的安全实现。
 *
 * <p>为什么不用 {@link java.util.Collection#removeIf}：
 * 本项目开启 core library desugaring（{@code desugar_jdk_libs 2.1.5}）且 {@code minSdk 23}。
 * 当接收者的静态类型是 {@code List}/{@code Collection} 时，D8 会把
 * {@code removeIf} 改写成 desugared 库的接口默认方法路径，
 * 绕过 {@code CopyOnWriteArrayList} 自己的覆盖实现；而接口默认实现用
 * 迭代器的 {@code remove()}，COW 的迭代器不支持，运行期直接抛
 * {@code UnsupportedOperationException}。
 *
 * <p>2026-11-13 模拟器实测：Agent 列表点某个 Agent 进资料页 → 列表视图
 * {@code onDetachedFromWindow} 注销身份监听 → 命中该缺陷，必崩。
 *
 * <p>这里改成倒序下标删除，对 {@code CopyOnWriteArrayList} 与普通
 * {@code ArrayList} 都成立，也不依赖任何默认方法的虚分派。
 */
public final class OxSafeRemove {

    private OxSafeRemove() {}

    /**
     * 删除所有满足条件的元素。
     *
     * @return 实际删除的个数
     */
    public static <T> int removeIf(@NonNull List<T> list, @NonNull Predicate<T> test) {
        int removed = 0;
        for (int i = list.size() - 1; i >= 0; i--) {
            T item;
            try {
                item = list.get(i);
            } catch (IndexOutOfBoundsException e) {
                // 并发修改时快照可能已经变短；跳过这一格即可，不抛给调用方。
                continue;
            }
            if (!test.test(item)) continue;
            try {
                list.remove(i);
                removed++;
            } catch (IndexOutOfBoundsException | UnsupportedOperationException ignored) {
                // 同上：并发删除已经把它拿掉了。
            }
        }
        return removed;
    }
}
