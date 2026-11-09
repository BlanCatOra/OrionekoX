package org.telegram.ox;

import org.json.JSONObject;
import org.junit.Test;

import java.util.ArrayList;
import java.util.List;

import static org.junit.Assert.*;

/**
 * 工具注册表的执行结果契约。
 *
 * <p>B05.6.2 的核心要求：状态来自执行/协议事实，不能靠正文前缀猜，也不能
 * 把「没抛异常」当成成功。这里对每个注册工具做静态检查，并对不依赖
 * Android 运行时的工具做真实调用。
 *
 * <p>不覆盖：需要 Activity、无障碍服务、容器、网络或用户授权的工具。
 * 它们只检查「是否还走 legacy UNKNOWN」。
 */
public class OxToolOutcomeContractTest {

    /** 这些工具依赖 Android 运行时，JVM 里不能真调。 */
    private static final String[] ANDROID_BOUND = {
            "device_info", "get_me", "container_status", "remember", "recall",
            "memory_search", "memory_verify", "open_url", "list_skills", "read_skill",
            "shell_in_container", "http_get", "list_dir", "read_file", "write_file",
            "ui_dump", "app_open", "notify", "get_time", "delete_file", "glob",
            "grep", "view_image", "edit_file", "terminal_exec", "clipboard",
    };

    @Test public void registryIsNotEmpty() {
        assertTrue("工具注册表为空", OxBuiltinTools.ALL.size() > 0);
    }

    /**
     * 每个工具都必须有自己的结果契约，不能落回 {@code OxTool} 的默认
     * legacy 实现（那个把任何返回值都标成 UNKNOWN）。
     *
     * <p>判定方式：默认实现在 {@code OxTool.class} 上声明，子类覆盖后
     * {@code getDeclaringClass()} 会变成子类。
     */
    @Test public void everyToolDeclaresItsOwnOutcomeContract() throws Exception {
        List<String> legacy = new ArrayList<>();
        for (OxTool tool : OxBuiltinTools.ALL.values()) {
            java.lang.reflect.Method m = tool.getClass().getMethod(
                    "executeResultWithAgent", JSONObject.class, OxAgent.class);
            if (m.getDeclaringClass() == OxTool.class) legacy.add(tool.name());
        }
        assertTrue("仍走 legacy UNKNOWN 的工具: " + legacy, legacy.isEmpty());
    }

    /** 工具名不能重复，注册表键必须等于 name()。 */
    @Test public void registryKeysMatchToolNames() {
        for (java.util.Map.Entry<String, OxTool> e : OxBuiltinTools.ALL.entrySet()) {
            assertEquals(e.getKey(), e.getValue().name());
        }
    }

    /** 每个工具都要有非空描述和参数 schema。 */
    @Test public void everyToolDescribesItself() {
        for (OxTool tool : OxBuiltinTools.ALL.values()) {
            assertNotNull(tool.name());
            assertFalse("空名字", tool.name().isEmpty());
            assertNotNull("缺少描述: " + tool.name(), tool.description());
            assertFalse("空描述: " + tool.name(), tool.description().isEmpty());
            assertNotNull("缺少 schema: " + tool.name(), tool.parameters());
            String policy = tool.defaultPolicy();
            assertTrue("非法 policy: " + tool.name() + " = " + policy,
                    OxTool.POLICY_AUTO.equals(policy) || OxTool.POLICY_ASK.equals(policy)
                            || OxTool.POLICY_DENY.equals(policy));
        }
    }

    /**
     * 参数缺失时必须明确失败，不能返回成功。
     *
     * <p>只测不碰 Android 运行时的工具：read_skill 的空 name 分支在
     * 读文件之前就返回，可以安全调用。
     */
    @Test public void missingArgumentsFailExplicitly() {
        OxTool readSkill = OxBuiltinTools.ALL.get("read_skill");
        assertNotNull(readSkill);
        OxToolResult result = readSkill.invoke(new JSONObject(), null);
        assertEquals(OxToolResult.State.FAILED, result.state);
        assertTrue(result.output.startsWith("error:"));
    }
}
