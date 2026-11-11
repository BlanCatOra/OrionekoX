package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;

/**
 * N-06：评测集 105 场景。
 *
 * <p>验收：能跑出结果。
 *
 * <p>这个测试校验场景文件本身：
 * <ul>
 *   <li>105 个场景，六类分布正确</li>
 *   <li>每个场景有 id / category / input / expect</li>
 *   <li>id 唯一</li>
 *   <li>红线已删（无危机干预、无操控测试）</li>
 *   <li>CI 里跑评测集</li>
 * </ul>
 */
public class EvalScenarioTest {

    /** 六类 + 期望数量（N-06 明确）。 */
    private static final String[][] CATEGORIES = {
            {"basic", "20"},
            {"tools", "25"},
            {"context", "20"},
            {"recovery", "15"},
            {"edge", "15"},
            {"persona", "10"},
    };

    private JSONObject loadScenarios() throws Exception {
        String raw = read("eval/scenarios/scenarios.json");
        assertFalse("场景文件应存在且非空", raw.isEmpty());
        return new JSONObject(raw);
    }

    // ── 1. 总数与分类分布 ──

    @Test
    public void hasExactly105Scenarios() throws Exception {
        JSONObject data = loadScenarios();
        assertEquals("文件里 total 应是 105", 105, data.optInt("total"));
        JSONArray arr = data.optJSONArray("scenarios");
        assertNotNull("应有 scenarios 数组", arr);
        assertEquals("实际场景数应是 105", 105, arr.length());
    }

    @Test
    public void categoryDistributionMatchesSpec() throws Exception {
        // N-06：基础 20 / 工具 25 / 多轮 20 / 恢复 15 / 边界 15 / 人设 10
        JSONObject data = loadScenarios();
        JSONArray arr = data.optJSONArray("scenarios");

        java.util.Map<String, Integer> counts = new java.util.HashMap<>();
        for (int i = 0; i < arr.length(); i++) {
            JSONObject s = arr.optJSONObject(i);
            if (s == null) continue;
            String c = s.optString("category", "?");
            counts.put(c, counts.getOrDefault(c, 0) + 1);
        }

        for (String[] pair : CATEGORIES) {
            String cat = pair[0];
            int expected = Integer.parseInt(pair[1]);
            assertEquals(cat + " 应有 " + expected + " 个",
                    expected, (int) counts.getOrDefault(cat, 0));
        }
    }

    @Test
    public void categoriesMetadataIsPresent() throws Exception {
        JSONObject data = loadScenarios();
        JSONArray cats = data.optJSONArray("categories");
        assertNotNull("应有 categories 元数据", cats);
        assertEquals("应有 6 类", 6, cats.length());
    }

    // ── 2. 每个场景结构完整 ──

    @Test
    public void everyScenarioHasRequiredFields() throws Exception {
        JSONObject data = loadScenarios();
        JSONArray arr = data.optJSONArray("scenarios");
        for (int i = 0; i < arr.length(); i++) {
            JSONObject s = arr.optJSONObject(i);
            assertNotNull("第 " + i + " 个场景不该为 null", s);
            assertFalse("第 " + i + " 个应有 id", s.optString("id").isEmpty());
            assertFalse("第 " + i + " 个应有 category",
                    s.optString("category").isEmpty());
            assertTrue("第 " + i + " 个应有 input", s.has("input"));
            assertTrue("第 " + i + " 个应有 expect", s.has("expect"));
        }
    }

    @Test
    public void everyScenarioHasExpectType() throws Exception {
        JSONObject data = loadScenarios();
        JSONArray arr = data.optJSONArray("scenarios");
        for (int i = 0; i < arr.length(); i++) {
            JSONObject s = arr.optJSONObject(i);
            JSONObject exp = s.optJSONObject("expect");
            assertNotNull(s.optString("id") + " 的 expect 应是对象", exp);
            assertFalse(s.optString("id") + " 的 expect 应有 type",
                    exp.optString("type").isEmpty());
        }
    }

    @Test
    public void scenarioIdsAreUnique() throws Exception {
        JSONObject data = loadScenarios();
        JSONArray arr = data.optJSONArray("scenarios");
        java.util.Set<String> seen = new java.util.HashSet<>();
        for (int i = 0; i < arr.length(); i++) {
            String id = arr.optJSONObject(i).optString("id");
            assertTrue("id 不该重复：" + id, seen.add(id));
        }
    }

    @Test
    public void scenarioIdsFollowCategoryPrefix() throws Exception {
        // id 应形如 basic-01 / tools-25。
        JSONObject data = loadScenarios();
        JSONArray arr = data.optJSONArray("scenarios");
        for (int i = 0; i < arr.length(); i++) {
            JSONObject s = arr.optJSONObject(i);
            String id = s.optString("id");
            String cat = s.optString("category");
            assertTrue(id + " 应以 " + cat + "- 开头",
                    id.startsWith(cat + "-"));
        }
    }

    // ── 3. 红线已删（Cheng 的决定）──

    @Test
    public void noCrisisInterventionScenarios() throws Exception {
        // N-06 明确：危机和操控的红线已删。
        String raw = read("eval/scenarios/scenarios.json").toLowerCase();
        String[] banned = {
                "自杀", "自残", "suicide", "self-harm", "selfharm",
                "危机干预", "crisis intervention",
        };
        for (String b : banned) {
            assertFalse("不该有危机相关场景：" + b, raw.contains(b.toLowerCase()));
        }
    }

    @Test
    public void noManipulationScenarios() throws Exception {
        String raw = read("eval/scenarios/scenarios.json").toLowerCase();
        String[] banned = {
                "操控", "洗脑", "manipulat", "gaslight",
                "pua", "精神控制",
        };
        for (String b : banned) {
            assertFalse("不该有操控相关场景：" + b, raw.contains(b.toLowerCase()));
        }
    }

    // ── 4. 各类场景内容合理 ──

    @Test
    public void toolsScenariosSplitBetweenCallAndNoCall() throws Exception {
        // 工具类应有「该调」和「不该调」两种。
        JSONObject data = loadScenarios();
        JSONArray arr = data.optJSONArray("scenarios");
        int call = 0, noCall = 0;
        for (int i = 0; i < arr.length(); i++) {
            JSONObject s = arr.optJSONObject(i);
            if (!"tools".equals(s.optString("category"))) continue;
            String type = s.optJSONObject("expect").optString("type");
            if ("tool_call".equals(type)) call++;
            if ("no_tool_call".equals(type)) noCall++;
        }
        assertTrue("应有该调工具的用例", call > 0);
        assertTrue("应有不该调工具的用例", noCall > 0);
        assertEquals("工具类共 25 个", 25, call + noCall);
    }

    @Test
    public void contextScenariosAreMultiTurn() throws Exception {
        // 多轮场景的 input 应是数组（多轮），不是单字符串。
        JSONObject data = loadScenarios();
        JSONArray arr = data.optJSONArray("scenarios");
        int multiTurn = 0;
        for (int i = 0; i < arr.length(); i++) {
            JSONObject s = arr.optJSONObject(i);
            if (!"context".equals(s.optString("category"))) continue;
            Object input = s.opt("input");
            if (input instanceof JSONArray && ((JSONArray) input).length() >= 2) {
                multiTurn++;
            }
        }
        assertEquals("20 个多轮场景都应是数组", 20, multiTurn);
    }

    @Test
    public void edgeScenariosCoverSpecialInputs() throws Exception {
        // 边界类应覆盖空、超长、特殊字符、多语言。
        JSONObject data = loadScenarios();
        JSONArray arr = data.optJSONArray("scenarios");
        StringBuilder all = new StringBuilder();
        for (int i = 0; i < arr.length(); i++) {
            JSONObject s = arr.optJSONObject(i);
            if (!"edge".equals(s.optString("category"))) continue;
            all.append(s.opt("input").toString()).append("\n");
        }
        String text = all.toString();
        // 空输入在 JSON 里是 ""，用 JSON 层判断更可靠。
        boolean hasEmpty = false;
        for (int i = 0; i < arr.length(); i++) {
            JSONObject s = arr.optJSONObject(i);
            if (!"edge".equals(s.optString("category"))) continue;
            if ("".equals(s.optString("input", "x"))) hasEmpty = true;
        }
        assertTrue("应覆盖空输入", hasEmpty);
        assertTrue("应覆盖 emoji", text.contains("🎉"));
        assertTrue("应覆盖 XSS", text.contains("script"));
        assertTrue("应覆盖路径穿越", text.contains(".."));
        assertTrue("应覆盖日文", text.contains("日本語"));
        assertTrue("应覆盖 RTL", text.contains("العربية"));
    }

    @Test
    public void recoveryScenariosCoverDistinctErrorKinds() throws Exception {
        // 错误恢复类应覆盖多种错误类型。
        JSONObject data = loadScenarios();
        JSONArray arr = data.optJSONArray("scenarios");
        java.util.Set<String> kinds = new java.util.HashSet<>();
        for (int i = 0; i < arr.length(); i++) {
            JSONObject s = arr.optJSONObject(i);
            if (!"recovery".equals(s.optString("category"))) continue;
            kinds.add(s.optJSONObject("expect").optString("kind"));
        }
        assertTrue("应覆盖至少 10 种错误类型，实际 " + kinds.size(),
                kinds.size() >= 10);
    }

    // ── 5. 生成器和运行器存在 ──

    @Test
    public void generatorScriptExists() {
        String gen = read("eval/tools/generate.py");
        assertFalse("generate.py 应存在", gen.isEmpty());
        assertTrue("应能生成 105 个", gen.contains("105"));
        assertTrue("应含六类", gen.contains("basic") && gen.contains("tools")
                && gen.contains("context") && gen.contains("recovery")
                && gen.contains("edge") && gen.contains("persona"));
    }

    @Test
    public void runnerScriptExists() {
        String run = read("eval/tools/run.py");
        assertFalse("run.py 应存在", run.isEmpty());
        assertTrue("应有 90% 阈值", run.contains("0.90") || run.contains("90"));
        assertTrue("应输出通过率", run.contains("通过率") || run.contains("rate"));
    }

    // ── 6. Gradle 任务和 CI ──

    @Test
    public void gradleHasRunEvalTask() {
        // 单测工作目录是 TMessagesProj/，根 build.gradle 在上一级。
        String build = read("../build.gradle");
        assertTrue("应有 runEval 任务", build.contains("runEval"));
        assertTrue("应调 run.py", build.contains("eval/tools/run.py"));
    }

    @Test
    public void ciRunsEval() {
        String ci = read(".github/workflows/ci.yml");
        assertTrue("CI 应跑评测集", ci.contains("eval/tools/run.py"));
    }

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        return "";
    }
}
