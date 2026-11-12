package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.Arrays;
import java.util.Collections;
import java.util.HashSet;
import java.util.Set;

/**
 * M6.4 / M6.5 / D08 / Q10=A：执行层工具安全边界与无人值守白名单硬闸。
 *
 * <p>核心原则：<b>Prompt 与 SKILL.md 文本不是安全边界</b>。即便模型忽略 Skill 说明、
 * 构造越权参数，或用户此前在工具页将某高危工具改成了 {@code auto}，
 * 只要处于后台 {@code unattended} 模式，或路径/参数越界，代码执行层一律硬拦截。
 */
public final class OxToolSecurityGate {

    private static final ThreadLocal<Boolean> UNATTENDED_THREAD_FLAG = new ThreadLocal<>();

    /** 后台无人值守唤醒唯一允许执行的只读/受控内部工具白名单。 */
    public static final Set<String> UNATTENDED_READONLY_ALLOWLIST =
            Collections.unmodifiableSet(new HashSet<>(Arrays.asList(
                    "weather_get",
                    "time",
                    "now",
                    "remember",
                    "recall",
                    "memory_search",
                    "memory_verify",
                    "list_dir",
                    "read_file",
                    "glob",
                    "grep",
                    "skill_list",
                    "skill_read",
                    "skill_read_ref"
            )));

    /** 涉及工作区路径参数的工具集合。 */
    private static final Set<String> WORKSPACE_PATH_TOOLS =
            Collections.unmodifiableSet(new HashSet<>(Arrays.asList(
                    "list_dir", "read_file", "write_file", "edit_file",
                    "delete_file", "glob", "grep", "view_image"
            )));

    private OxToolSecurityGate() {}

    public static void bindThreadUnattended(boolean unattended) {
        if (unattended) UNATTENDED_THREAD_FLAG.set(Boolean.TRUE);
        else UNATTENDED_THREAD_FLAG.remove();
    }

    public static boolean isCurrentThreadUnattended() {
        return Boolean.TRUE.equals(UNATTENDED_THREAD_FLAG.get());
    }

    /**
     * 执行前安全门校验。返回 {@code null} 表示放行；返回非空 {@link OxToolResult} 表示在执行层直接拦截。
     */
    @Nullable
    public static OxToolResult checkBeforeExecute(@NonNull String toolName,
                                                  @Nullable JSONObject args,
                                                  @NonNull OxAgent agent,
                                                  boolean unattended) {
        String name = toolName.trim();
        if (name.isEmpty()) {
            return OxToolResult.failed("error: empty tool name", "security_gate");
        }

        // 1. 任何模式下禁止任意 SQL 或任意跨应用 Intent 伪工具
        if ("raw_sql".equalsIgnoreCase(name) || "arbitrary_intent".equalsIgnoreCase(name)) {
            return OxToolResult.denied("denied: 禁止任意 SQL 或未受控跨应用 Intent 调用", "security_gate");
        }

        // 2. 工作区路径参数静态前置防护（防 NUL 字节、绝对路径、.. 越界）
        if (WORKSPACE_PATH_TOOLS.contains(name) && args != null) {
            for (String key : new String[]{"path", "file", "file_path", "target"}) {
                if (!args.has(key)) continue;
                String p = args.optString(key, "");
                if (p.indexOf('\0') >= 0) {
                    return OxToolResult.denied("denied: 路径包含非法空字节", "workspace_guard");
                }
                String norm = p.trim().replace('\\', '/');
                if (norm.startsWith("/") || norm.equals("..")
                        || norm.startsWith("../") || norm.contains("/../") || norm.endsWith("/..")) {
                    return OxToolResult.denied(
                            "denied: 越界路径已拦截（仅允许访问当前 Agent 的 oxworkspace 目录）：" + p,
                            "workspace_guard");
                }
            }
        }

        // 3. 后台无人值守硬边界（D08 / Q10=A / M6.5）：即使工具被设为 POLICY_AUTO 也绝对拦截高危动作
        if (unattended) {
            if (name.startsWith("ui_") || "app_open".equals(name)) {
                return OxToolResult.denied(
                        "blocked_unattended_accessibility: 后台无人值守模式严禁执行跨应用无障碍或启动外部应用 (" + name + ")",
                        "unattended_gate");
            }
            if ("email_send_external".equals(name)) {
                return OxToolResult.denied(
                        "blocked_unattended_email: 后台无人值守模式严禁对外发送邮件，仅允许生成待审草稿",
                        "unattended_gate");
            }
            if ("shell".equals(name) || "exec".equals(name) || name.startsWith("container_")) {
                return OxToolResult.denied(
                        "blocked_unattended_shell: 后台无人值守模式禁止执行终端/容器命令 (" + name + ")",
                        "unattended_gate");
            }
            if ("letter_draft".equals(name)) {
                if (!OxMode.isAutoWakeAllowDrafts()) {
                    return OxToolResult.denied(
                            "denied: 用户未开启自动唤醒「允许生成信件草稿」授权",
                            "unattended_gate");
                }
                return null; // 允许以 [自动草稿] 落盘
            }
            if (!UNATTENDED_READONLY_ALLOWLIST.contains(name)) {
                return OxToolResult.denied(
                        "blocked_unattended_tool: 工具不在后台无人值守白名单内 (" + name + ")",
                        "unattended_gate");
            }
        }

        return null;
    }
}
