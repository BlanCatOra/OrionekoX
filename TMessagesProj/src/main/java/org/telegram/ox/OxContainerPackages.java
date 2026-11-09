package org.telegram.ox;

import android.content.Context;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * 容器可选组件。
 *
 * <p>J05 要求「组件勾选真正进入安装计划，实际安装结果与勾选状态分开显示」。
 * 两件事必须分开：
 * <ul>
 *   <li><b>勾选</b>是用户的意图，存在设置里；</li>
 *   <li><b>已装</b>是容器里的实际状态，靠 {@code dpkg -l} 查出来。</li>
 * </ul>
 * 勾了但没装上（网络失败、包名不对）必须如实显示，不能因为勾了就画个勾。
 *
 * <p>组件用 apt 包名。安装走容器里的 {@code apt-get install -y}，
 * 需要容器先装好。
 */
public final class OxContainerPackages {

    /** 一个可选组件。 */
    public static final class Pkg {
        /** apt 包名。 */
        @NonNull public final String id;
        /** 显示名。 */
        @NonNull public final String label;
        /** 一句话说明装它有什么用。 */
        @NonNull public final String note;

        Pkg(@NonNull String id, @NonNull String label, @NonNull String note) {
            this.id = id;
            this.label = label;
            this.note = note;
        }
    }

    /**
     * 组件清单。
     *
     * <p>只放真正有用、体积可控的：git 用于拉代码，python3 用于脚本，
     * curl 用于网络调试，vim 用于编辑，build-essential 用于编译。
     * 不放桌面环境和大型运行时——那是另一个量级。
     */
    private static final Map<String, Pkg> ALL = new LinkedHashMap<>();

    static {
        add("git", "git", "拉取和提交代码");
        add("python3", "Python 3", "跑脚本和数据处理");
        add("python3-pip", "pip", "装 Python 包");
        add("curl", "curl", "网络请求与调试");
        add("wget", "wget", "下载文件");
        add("vim", "vim", "终端里编辑文件");
        add("nano", "nano", "更简单的终端编辑器");
        add("build-essential", "编译工具链", "gcc / make，编译源码");
        add("openssh-client", "ssh 客户端", "连远程服务器");
        add("jq", "jq", "处理 JSON");
    }

    private static void add(@NonNull String id, @NonNull String label, @NonNull String note) {
        ALL.put(id, new Pkg(id, label, note));
    }

    private OxContainerPackages() {
    }

    /** 全部可选组件。 */
    @NonNull
    public static List<Pkg> all() {
        return new ArrayList<>(ALL.values());
    }

    @Nullable
    public static Pkg get(@Nullable String id) {
        return id == null ? null : ALL.get(id);
    }

    /**
     * 用户勾选的组件。
     *
     * <p>存成逗号分隔的 id 串。这是「意图」，不代表已经装上。
     */
    @NonNull
    public static List<String> selected() {
        String raw = OxMode.getContainerPackages();
        List<String> out = new ArrayList<>();
        if (raw == null || raw.isEmpty()) return out;
        for (String part : raw.split(",")) {
            String id = part.trim();
            if (!id.isEmpty() && ALL.containsKey(id)) out.add(id);
        }
        return out;
    }

    /** 设置勾选。只接受已知 id，未知的丢掉。 */
    public static void setSelected(@NonNull List<String> ids) {
        StringBuilder sb = new StringBuilder();
        for (String id : ids) {
            if (!ALL.containsKey(id)) continue;
            if (sb.length() > 0) sb.append(',');
            sb.append(id);
        }
        OxMode.setContainerPackages(sb.toString());
    }

    /** 切换一个组件的勾选状态。 */
    public static void toggle(@NonNull String id) {
        List<String> cur = selected();
        if (cur.contains(id)) cur.remove(id);
        else cur.add(id);
        setSelected(cur);
    }

    /**
     * 查某个组件在容器里是否真的装了。
     *
     * <p>用 {@code dpkg -s 包名} 查，退出码 0 才算装了。容器没装好时
     * 一律返回 false——不能因为勾了就报「已装」。
     */
    public static boolean installed(@NonNull String id) {
        if (!OxContainerManager.isRootfsReady()) return false;
        try {
            OxToolResult r = OxContainerManager.runResult(
                    "dpkg -s " + id + " >/dev/null 2>&1 && echo OX_YES || echo OX_NO", 8000);
            return r != null && r.output != null && r.output.contains("OX_YES");
        } catch (Throwable t) {
            OxLog.ignorable("OxContainerPackages", "查询组件安装状态失败", t);
            return false;
        }
    }

    /**
     * 安装勾选但还没装的组件。
     *
     * <p>返回每个组件的结果，成功失败分开。调用方据此显示「实际安装结果」，
     * 而不是笼统说「安装完成」。
     */
    @NonNull
    public static List<Result> installSelected() {
        List<Result> out = new ArrayList<>();
        if (!OxContainerManager.isRootfsReady()) {
            for (String id : selected()) {
                out.add(new Result(id, false, "容器还没装好"));
            }
            return out;
        }
        for (String id : selected()) {
            if (installed(id)) {
                out.add(new Result(id, true, "已经装过"));
                continue;
            }
            try {
                // apt-get update 只在第一次需要，这里每次装前都跑一遍太慢，
                // 直接装；装不上再提示用户手动 update。
                OxToolResult r = OxContainerManager.runResult(
                        "apt-get install -y --no-install-recommends " + id + " 2>&1", 180_000);
                boolean ok = r != null && r.exitCode != null && r.exitCode == 0;
                String detail = ok ? "安装成功"
                        : (r == null ? "没有输出"
                        : "退出码 " + r.exitCode + "：" + tail(r.output, 200));
                out.add(new Result(id, ok, detail));
            } catch (Throwable t) {
                out.add(new Result(id, false, "失败：" + t.getMessage()));
            }
        }
        return out;
    }

    /** 取输出末尾若干字符，用于错误摘要。 */
    @NonNull
    private static String tail(@Nullable String s, int n) {
        if (s == null) return "";
        String t = s.trim();
        return t.length() <= n ? t : "…" + t.substring(t.length() - n);
    }

    /** 一个组件的安装结果。 */
    public static final class Result {
        @NonNull public final String id;
        public final boolean ok;
        @NonNull public final String detail;

        Result(@NonNull String id, boolean ok, @NonNull String detail) {
            this.id = id;
            this.ok = ok;
            this.detail = detail;
        }
    }
}
