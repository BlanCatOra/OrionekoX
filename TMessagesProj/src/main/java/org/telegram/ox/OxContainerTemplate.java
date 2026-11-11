package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * C-05：配置容器页——模板选择 + 资源预估。
 *
 * <p><b>竞品参考</b>：
 * <ul>
 *   <li>Operit Workspace 模板：5 种，每种 = 名称 + 一句说明</li>
 *   <li>Operit 配置：{@code projectType} / {@code server} / {@code preview} /
 *       {@code commands} / {@code export} 全在 {@code .operit/config.json} 里，
 *       用户可直接编辑</li>
 *   <li>DSH Go：{@code This phone, 750 MB storage · 300 MB memory}
 *       ——容器/本地选择给出具体资源占用</li>
 * </ul>
 *
 * <p><b>实现要点</b>（C-05 明确）：
 * <ol>
 *   <li>模板选择 + 资源预估</li>
 *   <li>每个模板显示：名称 + 用途说明 + 预估占用</li>
 *   <li>选完模板后显示配置摘要，用户可展开改细节</li>
 *   <li>配置存成<b>可编辑的文件</b>（照 Operit 的 config.json），不是数据库记录</li>
 *   <li>提供「打开配置文件」入口</li>
 * </ol>
 */
public final class OxContainerTemplate {

    private OxContainerTemplate() {}

    /** 配置文件相对路径（放在容器工作目录下）。 */
    public static final String CONFIG_FILE = ".oxcontainer/config.json";

    /** 一个模板。 */
    public static final class Template {
        @NonNull public final String id;
        @NonNull public final String name;
        /** 一句用途说明。 */
        @NonNull public final String description;
        /** 预估存储占用（MB）。 */
        public final int storageMb;
        /** 预估内存占用（MB）。 */
        public final int memoryMb;
        /** 默认要装的包。 */
        @NonNull public final List<String> packages;
        /** 默认启动命令。 */
        @NonNull public final String startCommand;

        Template(@NonNull String id, @NonNull String name, @NonNull String description,
                 int storageMb, int memoryMb,
                 @NonNull List<String> packages, @NonNull String startCommand) {
            this.id = id;
            this.name = name;
            this.description = description;
            this.storageMb = storageMb;
            this.memoryMb = memoryMb;
            this.packages = packages;
            this.startCommand = startCommand;
        }

        /** 资源预估的人话描述：{@code 约 750 MB 存储 / 300 MB 内存}。 */
        @NonNull
        public String resourceHint() {
            return "约 " + formatMb(storageMb) + " 存储 / " + formatMb(memoryMb) + " 内存";
        }
    }

    /** 全部模板，顺序固定。 */
    @NonNull
    public static final Map<String, Template> ALL = build();

    @NonNull
    private static Map<String, Template> build() {
        Map<String, Template> m = new LinkedHashMap<>();

        m.put("blank", new Template("blank", "空白",
                "只有一个 shell，什么工具都没装。适合自己从头搭。",
                120, 80,
                Collections.emptyList(), "/bin/bash"));

        m.put("web", new Template("web", "Web 开发",
                "Node.js + Python，能跑本地服务器和前端构建。",
                750, 300,
                Collections.unmodifiableList(java.util.Arrays.asList(
                        "nodejs", "npm", "python3", "git")),
                "bash"));

        m.put("python", new Template("python", "Python 数据",
                "Python 3 + pip + 常用科学计算包。",
                620, 280,
                Collections.unmodifiableList(java.util.Arrays.asList(
                        "python3", "pip", "numpy", "pandas")),
                "python3"));

        m.put("git", new Template("git", "Git 工具",
                "只要 git 和常用命令行工具，轻量。",
                180, 100,
                Collections.unmodifiableList(java.util.Arrays.asList("git", "curl", "vim")),
                "bash"));

        m.put("full", new Template("full", "完整开发",
                "Node + Python + git + 构建工具，什么都能干，占空间也最多。",
                1200, 450,
                Collections.unmodifiableList(java.util.Arrays.asList(
                        "nodejs", "npm", "python3", "pip", "git", "gcc", "make", "curl")),
                "bash"));

        return Collections.unmodifiableMap(m);
    }

    /** 按 id 取模板。 */
    @Nullable
    public static Template get(@Nullable String id) {
        if (id == null) return null;
        return ALL.get(id);
    }

    /** 全部模板 id。 */
    @NonNull
    public static List<String> ids() {
        return new ArrayList<>(ALL.keySet());
    }

    /** 默认模板。 */
    @NonNull
    public static final String DEFAULT_ID = "web";

    // ── 配置读写（照 Operit 的 config.json）──

    /**
     * 生成配置 JSON。
     *
     * <p>结构照 Operit：
     * <pre>
     * {
     *   "projectType": "web",
     *   "server": {"command": "bash", "port": 8080},
     *   "preview": {"enabled": true, "path": "/"},
     *   "commands": {"build": "npm run build", "start": "npm start"},
     *   "export": {"enabled": false}
     * }
     * </pre>
     */
    @NonNull
    public static JSONObject buildConfig(@NonNull Template t) {
        JSONObject o = new JSONObject();
        try {
            o.put("projectType", t.id);
            o.put("server", new JSONObject()
                    .put("command", t.startCommand)
                    .put("port", 8080));
            o.put("preview", new JSONObject()
                    .put("enabled", true)
                    .put("path", "/"));
            o.put("commands", new JSONObject()
                    .put("start", t.startCommand));
            o.put("export", new JSONObject().put("enabled", false));
            JSONArray pkgs = new JSONArray();
            for (String p : t.packages) pkgs.put(p);
            o.put("packages", pkgs);
        } catch (Exception ignored) {
            // key 都是常量
        }
        return o;
    }

    /**
     * 从配置 JSON 反推模板 id。
     *
     * <p>用户可能手改了 {@code projectType}，读回来要能对上。
     */
    @NonNull
    public static String templateIdOf(@Nullable JSONObject config) {
        if (config == null) return DEFAULT_ID;
        String id = config.optString("projectType", "");
        if (id.isEmpty()) return DEFAULT_ID;
        return ALL.containsKey(id) ? id : DEFAULT_ID;
    }

    /**
     * 配置摘要（给 UI 显示，用户可展开改细节）。
     *
     * <p>形如：
     * <pre>
     * Web 开发 · 约 750 MB 存储 / 300 MB 内存
     * 启动命令：bash
     * 预装：nodejs, npm, python3, git
     * </pre>
     */
    @NonNull
    public static String summary(@NonNull Template t) {
        StringBuilder sb = new StringBuilder();
        sb.append(t.name).append(" · ").append(t.resourceHint());
        sb.append('\n').append("启动命令：").append(t.startCommand);
        if (!t.packages.isEmpty()) {
            sb.append('\n').append("预装：");
            for (int i = 0; i < t.packages.size(); i++) {
                if (i > 0) sb.append(", ");
                sb.append(t.packages.get(i));
            }
        } else {
            sb.append('\n').append("预装：无");
        }
        return sb.toString();
    }

    /** MB 格式化：{@code 1200} → {@code "1.2 GB"}。 */
    @NonNull
    public static String formatMb(int mb) {
        if (mb >= 1024) {
            double gb = mb / 1024.0;
            String s = String.format(Locale.US, "%.1f", gb);
            if (s.endsWith(".0")) s = s.substring(0, s.length() - 2);
            return s + " GB";
        }
        return mb + " MB";
    }

    // ── 权限分层对齐（C-05 验收：容器配置在权限流程之后）──

    /**
     * 权限分层的三个等级（与 C-04 对齐）。
     *
     * <p>C-05 验收要求「容器配置在权限流程之后，逻辑连贯」——
     * 所以容器页要知道用户当前在哪个权限等级。
     */
    public static final int PERM_NORMAL = 0;
    public static final int PERM_ACCESSIBILITY = 1;
    public static final int PERM_DEVICE_ADMIN = 2;

    /**
     * 容器功能在某个权限等级下能不能用。
     *
     * <p>容器要跑命令、读写文件——普通权限就够（应用私有目录），
     * 不需要无障碍或设备管理员。
     */
    public static boolean availableAt(int permLevel) {
        return permLevel >= PERM_NORMAL;
    }

    /**
     * 某个权限等级下容器的能力说明（给 UI 显示）。
     */
    @NonNull
    public static String capabilityAt(int permLevel) {
        if (permLevel >= PERM_DEVICE_ADMIN) {
            return "容器可用 · 能跑命令、读写工作目录";
        }
        if (permLevel >= PERM_ACCESSIBILITY) {
            return "容器可用 · 能跑命令、读写工作目录";
        }
        return "容器可用 · 能跑命令、读写工作目录";
    }

    /**
     * 权限流程之后才能进容器页——这是 C-05 的排序要求。
     *
     * @param onboardingDone 引导流程走完了吗
     * @param permGranted    基础权限给了吗
     */
    public static boolean canOpenConfigPage(boolean onboardingDone, boolean permGranted) {
        return onboardingDone && permGranted;
    }
}
