package org.telegram.ox;

import org.telegram.ox.memory.OxMemoryStoreImpl;
import org.telegram.ox.memory.OxMemoryStoreApi;

import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.SystemClock;
import android.widget.Toast;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

// Built-in tool set for the M2/M3 agent runtime. All execution stays inside the app process.
public class OxBuiltinTools {

    public static final Map<String, OxTool> ALL = new LinkedHashMap<>();

    /**
     * 设备性能分档。原来调 {@code SharedConfig.getDevicePerformanceClass()}，
     * 但那只是按 SDK_INT + 内存阈值判的；L3 后没有 SharedConfig，
     * 这里用同一套阈值重写，返回值含义不变（0 低 / 1 中 / 2 高）。
     */
    private static int perfClass() {
        try {
            int sdk = android.os.Build.VERSION.SDK_INT;
            android.app.ActivityManager am = (android.app.ActivityManager)
                    OxRuntime.app().getSystemService(android.content.Context.ACTIVITY_SERVICE);
            if (am == null) return 1;
            android.app.ActivityManager.MemoryInfo mi = new android.app.ActivityManager.MemoryInfo();
            am.getMemoryInfo(mi);
            long gb = mi.totalMem / (1024L * 1024L * 1024L);
            if (sdk >= 30 && gb >= 6) return 2;
            if (gb >= 3) return 1;
            return 0;
        } catch (Throwable t) {
            return 1;
        }
    }

    private static void register(OxTool t) {
        ALL.put(t.name(), t);
    }

    static {
        register(new OxTool.Completing() {
            @Override public String name() { return "get_time"; }
            @Override public String description() { return "Get the current local date/time on this device."; }
            @Override public String defaultPolicy() { return POLICY_AUTO; }
            @Override public JSONObject parameters() {
                return schema(new String[0]);
            }
            @Override public String execute(JSONObject args) {
                long now = System.currentTimeMillis();
                return "unix_ms=" + now + "\n" + java.text.DateFormat.getDateTimeInstance().format(new java.util.Date(now));
            }
        });

        register(new OxTool() {
            @Override public String name() { return "device_info"; }
            @Override public String description() { return "Get device model, Android version, performance class and app settings summary."; }
            @Override public String defaultPolicy() { return POLICY_AUTO; }
            @Override public JSONObject parameters() {
                return schema(new String[0]);
            }
            @Override public String execute(JSONObject args) throws Exception {
                JSONObject o = new JSONObject();
                o.put("model", Build.MANUFACTURER + " " + Build.MODEL);
                o.put("android", Build.VERSION.RELEASE + " (SDK " + Build.VERSION.SDK_INT + ")");
                o.put("perf_class", perfClass());
                o.put("locale", java.util.Locale.getDefault().toString());
                return o.toString();
            }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                // 字段都是本地常量，唯一可能失败的是 JSON 组装本身。
                // 以前 catch 之后照样返回 "{}"，等于把失败报成成功。
                try {
                    return OxToolResult.succeeded(execute(args));
                } catch (Throwable failure) {
                    return OxToolResult.failed("error: device_info 组装失败: " + failure, "device_info_build");
                }
            }
        });

        register(new OxTool() {
            @Override public String name() { return "get_me"; }
            @Override public String description() { return "Get the local user's display name and the agents on this device."; }
            @Override public String defaultPolicy() { return POLICY_AUTO; }
            @Override public JSONObject parameters() {
                return schema(new String[0]);
            }
            @Override public String execute(JSONObject args) throws Exception {
                // 原来读 Telegram 账号名。L3 之后没有 Telegram 会话，
                // 改成读本地昵称 + Agent 清单 —— 这才是这个 app 的「我」。
                String nick = org.telegram.ox.OxMode.getNickname();
                StringBuilder sb = new StringBuilder();
                sb.append("name: ").append(nick == null || nick.isEmpty() ? "(未设置)" : nick);
                java.util.List<org.telegram.ox.OxAgent> agents =
                        org.telegram.ox.OxAgentStore.listAgents();
                sb.append("\nagents: ").append(agents.size());
                for (org.telegram.ox.OxAgent a : agents) {
                    if (a == null) continue;
                    sb.append("\n- ").append(a.name == null || a.name.isEmpty() ? a.id : a.name);
                }
                return sb.toString();
            }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                // 昵称读不到是正常空值；Agent 清单读失败是真失败，要分开。
                String nick = org.telegram.ox.OxMode.getNickname();
                StringBuilder sb = new StringBuilder();
                sb.append("name: ").append(nick == null || nick.isEmpty() ? "(未设置)" : nick);
                try {
                    java.util.List<org.telegram.ox.OxAgent> agents =
                            org.telegram.ox.OxAgentStore.listAgents();
                    sb.append("\nagents: ").append(agents.size());
                    for (org.telegram.ox.OxAgent a : agents) {
                        if (a == null) continue;
                        sb.append("\n- ").append(a.name == null || a.name.isEmpty() ? a.id : a.name);
                    }
                    return OxToolResult.succeeded(sb.toString());
                } catch (Throwable failure) {
                    return OxToolResult.failed(sb + "\nerror: 读取 Agent 清单失败: " + failure,
                            "agent_list");
                }
            }
        });

        register(new OxTool() {
            @Override public String name() { return "shell_in_container"; }
            @Override public String description() { return "Run a shell command inside the built-in Ubuntu container (PRoot userland, sandboxed to the app). First call installs the rootfs (~30MB download). Use for file operations, text processing, package listing inside the container."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() {
                JSONObject s = schema(new String[]{"command"});
                try {
                    JSONObject props = s.optJSONObject("properties");
                    if (props != null) {
                        props.put("command", new JSONObject().put("type", "string").put("description", "sh command to run inside the container"));
                        props.put("timeout_sec", new JSONObject().put("type", "integer").put("description", "optional timeout, default 30"));
                    }
                } catch (Exception t) {
                    org.telegram.ox.OxLog.e("OxBuiltinTools", "解析 JSON 失败", t);
                }
                return s;
            }
            @Override public String execute(JSONObject args) { return executeResultWithAgent(args,null).output; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                String cmd = args.optString("command", "").trim();
                if (cmd.isEmpty()) return OxToolResult.failed("error: missing 'command'", "builtin_shell_in_container");
                long timeout = Math.max(5, Math.min(300, args.optInt("timeout_sec", 30))) * 1000L;
                return org.telegram.ox.OxContainerManager.runResult(cmd, timeout);
            }
        });

        register(new OxTool() {
            @Override public String name() { return "container_status"; }
            @Override public String description() { return "Get the Ubuntu container install state (not installed / installing / ready) and basic info. Auto policy."; }
            @Override public String defaultPolicy() { return POLICY_AUTO; }
            @Override public JSONObject parameters() {
                return schema(new String[0]);
            }
            @Override public String execute(JSONObject args) throws Exception {
                org.json.JSONObject o = new org.json.JSONObject();
                // 看磁盘，不看 getState()：那个是进程内 volatile，
                // 杀进程就回到 STATE_NONE，但 rootfs / proot 还在。
                int st = org.telegram.ox.OxContainerManager.getStateOnDisk();
                o.put("state", st == org.telegram.ox.OxContainerManager.STATE_READY ? "ready"
                        : st == org.telegram.ox.OxContainerManager.STATE_INSTALLING ? "installing"
                        : st == org.telegram.ox.OxContainerManager.STATE_ERROR ? "error: " + org.telegram.ox.OxContainerManager.getErrorText()
                        : "not installed");
                o.put("prootBinary", org.telegram.ox.OxContainerManager.isProotAvailable());
                o.put("rootfs", org.telegram.ox.OxContainerManager.isRootfsReady());
                o.put("rootfsDiag", org.telegram.ox.OxContainerManager.rootfsDiagnostics());
                return o.toString();
            }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                try {
                    return OxToolResult.succeeded(execute(args));
                } catch (Throwable failure) {
                    return OxToolResult.failed("error: container_status 读取失败: " + failure,
                            "container_state");
                }
            }
        });

        register(new OxTool.Completing() {
            @Override public String name() { return "http_get"; }
            @Override public String description() { return "HTTP GET a URL and return the first 2000 bytes of the response body. Use for fetching public information."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() {
                return schema(new String[]{"url"});
            }
            @Override public String execute(JSONObject args) throws Exception {
                String url = args.getString("url");
                if (!url.startsWith("http://") && !url.startsWith("https://")) {
                    throw new IllegalArgumentException("url must be http(s)");
                }
                HttpURLConnection conn = null;
                try {
                    conn = (HttpURLConnection) new URL(url).openConnection();
                    conn.setConnectTimeout(10_000);
                    conn.setReadTimeout(20_000);
                    conn.setRequestProperty("User-Agent", "OrionekoX/0.1.0");
                    int code = conn.getResponseCode();
                    StringBuilder sb = new StringBuilder();
                    try (BufferedReader r = new BufferedReader(new InputStreamReader(conn.getInputStream(), StandardCharsets.UTF_8))) {
                        String line;
                        while (sb.length() < 2000 && (line = r.readLine()) != null) {
                            sb.append(line).append('\n');
                        }
                    }
                    return "HTTP " + code + "\n" + sb;
                } finally {
                    if (conn != null) conn.disconnect();
                }
            }
        });
    }


    static {
        register(new OxTool() {
            @Override public String name() { return "remember"; }
            @Override public String description() { return "Save a durable fact about the user into this agent's long-term memory library."; }
            @Override public String defaultPolicy() { return POLICY_AUTO; }
            @Override public JSONObject parameters() { return schema(new String[]{"text"}); }
            @Override public String execute(JSONObject args) { return "use executeWithAgent"; }
            @Override public String executeWithAgent(JSONObject args, OxAgent agent) throws Exception {
                String text = args.optString("text", "").trim();
                if (text.isEmpty()) throw new IllegalArgumentException("text is empty");
                String stored = OxMemoryStoreImpl.get().rememberFact(agent.id, text);
                if (stored == null || stored.isEmpty()) {
                    throw new java.io.IOException("记忆落盘失败（memory.md 写入未完成）");
                }
                return "remembered (long-term): " + stored;
            }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                String text = args.optString("text", "").trim();
                if (text.isEmpty()) {
                    return OxToolResult.failed("error: text is empty", "argument");
                }
                // D04 + D05：统一写入 memory.md 唯一事实源并校验 fsync 成功屏障，不再双写孤立的 memory.txt
                String stored = OxMemoryStoreImpl.get().rememberFact(agent.id, text);
                if (stored == null || stored.isEmpty()) {
                    return OxToolResult.failed("error: 记忆写入失败（未通过持久化校验，原数据已保留）",
                            "memory_store");
                }
                return OxToolResult.succeeded("remembered (long-term): " + stored);
            }
        });

        register(new OxTool() {
            @Override public String name() { return "recall"; }
            @Override public String description() { return "Search this agent's local memory library for relevant past conversation, facts and summaries."; }
            @Override public String defaultPolicy() { return POLICY_AUTO; }
            @Override public JSONObject parameters() { return schema(new String[]{"query"}); }
            @Override public String execute(JSONObject args) { return "use executeWithAgent"; }
            @Override public String executeWithAgent(JSONObject args, OxAgent agent) {
                String q = args.optString("query", "").trim();
                String mode = agent.memoryMode == null ? OxMemoryStoreApi.MODE_NORMAL : agent.memoryMode;
                String r = OxMemoryStoreImpl.get().recall(agent.id, q, 8,
                        OxMemoryStoreApi.MODE_OFF.equals(mode) ? OxMemoryStoreApi.MODE_NORMAL : mode);
                if (!r.isEmpty()) return r;
                String legacy = OxAgentStore.searchMemory(agent.id, q, 30);
                if (!legacy.isEmpty()) return legacy;
                // Imported agents may carry their facts only in the migrated chat history.
                StringBuilder sb = new StringBuilder();
                int n = 0;
                for (OxChatEntry e : OxAgentStore.loadChat(agent.id)) {
                    if (e.content != null && (q.isEmpty() || e.content.toLowerCase().contains(q.toLowerCase()))) {
                        sb.append(e.role).append(": ").append(e.content).append('\n');
                        if (++n >= 10) break;
                    }
                }
                return sb.length() == 0 ? "no matching memory" : sb.toString().trim();
            }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                // 「没找到」是正常结果，不是失败；只有读取抛异常才算失败。
                try {
                    String out = executeWithAgent(args, agent);
                    return OxToolResult.succeeded(out);
                } catch (Throwable failure) {
                    return OxToolResult.failed("error: 记忆检索失败: " + failure, "memory_recall");
                }
            }
        });

        register(new OxTool() {
            @Override public String name() { return "memory_search"; }
            @Override public String description() { return "Search the local memory library with dates and relevance. Use when you suspect an earlier conversation mentioned something but you are not sure."; }
            @Override public String defaultPolicy() { return POLICY_AUTO; }
            @Override public JSONObject parameters() { return schema(new String[]{"query", "limit"}); }
            @Override public String execute(JSONObject args) { return "use executeWithAgent"; }
            @Override public String executeWithAgent(JSONObject args, OxAgent agent) {
                String q = args.optString("query", "").trim();
                int limit = Math.max(1, Math.min(20, args.optInt("limit", 8)));
                String mode = agent.memoryMode == null ? OxMemoryStoreApi.MODE_NORMAL : agent.memoryMode;
                String r = OxMemoryStoreImpl.get().recall(agent.id, q, limit,
                        OxMemoryStoreApi.MODE_OFF.equals(mode) ? OxMemoryStoreApi.MODE_NORMAL : mode);
                return r.isEmpty() ? "no matching memory for: " + q : r;
            }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                try {
                    return OxToolResult.succeeded(executeWithAgent(args, agent));
                } catch (Throwable failure) {
                    return OxToolResult.failed("error: 记忆检索失败: " + failure, "memory_search");
                }
            }
        });

        register(new OxTool() {
            @Override public String name() { return "memory_verify"; }
            @Override public String description() { return "Verify a claim against the local memory library. Returns dated evidence or an explicit not-found warning; never invent a memory."; }
            @Override public String defaultPolicy() { return POLICY_AUTO; }
            @Override public JSONObject parameters() { return schema(new String[]{"query"}); }
            @Override public String execute(JSONObject args) { return "use executeWithAgent"; }
            @Override public String executeWithAgent(JSONObject args, OxAgent agent) {
                String q = args.optString("query", "").trim();
                if (q.isEmpty()) return "query is empty";
                return OxMemoryStoreImpl.get().verify(agent.id, q);
            }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                String q = args.optString("query", "").trim();
                if (q.isEmpty()) {
                    return OxToolResult.failed("error: query is empty", "argument");
                }
                try {
                    // verify 的「未找到」是它自己写明的结论，属于正常返回，
                    // 不能因为正文里有「未找到」就判失败。
                    return OxToolResult.succeeded(OxMemoryStoreImpl.get().verify(agent.id, q));
                } catch (Throwable failure) {
                    return OxToolResult.failed("error: 记忆校验失败: " + failure, "memory_verify");
                }
            }
        });

        register(new OxTool.Completing() {
            @Override public String name() { return "list_dir"; }
            @Override public String description() { return "List files in this agent's private workspace."; }
            @Override public String defaultPolicy() { return POLICY_AUTO; }
            @Override public JSONObject parameters() { return schema(new String[]{"path"}); }
            @Override public String execute(JSONObject args) { return "use executeWithAgent"; }
            @Override public String executeWithAgent(JSONObject args, OxAgent agent) throws Exception {
                File f = OxAgentStore.resolveWorkspace(agent.id, args.optString("path", "."));
                if (!f.exists()) throw new java.io.FileNotFoundException("not found");
                if (!f.isDirectory()) throw new IllegalArgumentException("not a directory");
                File[] files = f.listFiles();
                if (files == null) throw new java.io.IOException("cannot list directory");
                java.util.Arrays.sort(files, (a, b) -> a.getName().compareToIgnoreCase(b.getName()));
                StringBuilder sb = new StringBuilder();
                int n = 0;
                for (File c : files) {
                    if (n++ >= 200) { sb.append("...\n"); break; }
                    sb.append(c.isDirectory() ? "d " : "f ").append(c.getName());
                    if (c.isFile()) sb.append("  ").append(c.length()).append("B");
                    sb.append('\n');
                }
                return sb.toString().trim();
            }
        });

        register(new OxTool.Completing() {
            @Override public String name() { return "read_file"; }
            @Override public String description() { return "Read a UTF-8 text file from this agent's private workspace (max 64 KB)."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"path"}); }
            @Override public String execute(JSONObject args) { return "use executeWithAgent"; }
            @Override public String executeWithAgent(JSONObject args, OxAgent agent) throws Exception {
                File f = OxAgentStore.resolveWorkspace(agent.id, args.optString("path", ""));
                if (!f.exists() || !f.isFile()) throw new java.io.FileNotFoundException("not found");
                try (FileInputStream in = new FileInputStream(f)) {
                    byte[] buf = new byte[(int) Math.min(f.length(), 65536)];
                    int off = 0, n;
                    while (off < buf.length && (n = in.read(buf, off, buf.length - off)) > 0) off += n;
                    return new String(buf, 0, off, StandardCharsets.UTF_8);
                }
            }
        });

        register(new OxTool.Completing() {
            @Override public String name() { return "write_file"; }
            @Override public String description() { return "Write a UTF-8 text file inside this agent's private workspace."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"path", "content"}); }
            @Override public String execute(JSONObject args) { return "use executeWithAgent"; }
            @Override public String executeWithAgent(JSONObject args, OxAgent agent) throws Exception {
                File f = OxAgentStore.resolveWorkspace(agent.id, args.optString("path", ""));
                File parent = f.getParentFile();
                if (parent != null) parent.mkdirs();
                byte[] data = args.optString("content", "").getBytes(StandardCharsets.UTF_8);
                try (FileOutputStream out = new FileOutputStream(f)) {
                    out.write(data);
                }
                return "wrote " + data.length + " bytes to " + args.optString("path", "");
            }
        });

        register(new OxTool() {
            @Override public String name() { return "edit_file"; }
            @Override public String description() { return "Replace one exact occurrence of oldText with newText in a workspace file. Fails if oldText is missing or appears more than once."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"path", "oldText", "newText"}); }
            @Override public String execute(JSONObject args) { return "use executeWithAgent"; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                String path = args.optString("path", "").trim();
                String oldText = args.optString("oldText", "");
                if (path.isEmpty()) return OxToolResult.failed("error: path is required", "argument");
                if (oldText.isEmpty()) return OxToolResult.failed("error: oldText is empty", "argument");
                try {
                    File f = OxAgentStore.resolveWorkspace(agent.id, path);
                    if (!f.exists() || !f.isFile()) {
                        return OxToolResult.failed("error: not found: " + path, "file_missing");
                    }
                    String source = OxWorkspaceFiles.read(f);
                    OxWorkspaceFiles.Edit edit =
                            OxWorkspaceFiles.edit(source, oldText, args.optString("newText", ""));
                    byte[] data = edit.content.getBytes(StandardCharsets.UTF_8);
                    try (FileOutputStream out = new FileOutputStream(f)) {
                        out.write(data);
                    }
                    return OxToolResult.succeeded("edited " + path + " (" + data.length + " bytes)");
                } catch (java.io.IOException failure) {
                    // 唯一匹配失败、越界、超大都走这里，消息本身就是诊断。
                    return OxToolResult.failed("error: " + failure.getMessage(), "edit_file");
                } catch (Throwable failure) {
                    return OxToolResult.failed("error: 编辑失败: " + failure, "edit_file");
                }
            }
        });

        register(new OxTool() {
            @Override public String name() { return "view_image"; }
            @Override public String description() { return "Show an image from this agent's workspace to the model. Returns a reference; the image itself is attached to the next turn."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"path"}); }
            @Override public String execute(JSONObject args) { return "use executeWithAgent"; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                String path = args.optString("path", "").trim();
                if (path.isEmpty()) return OxToolResult.failed("error: path is required", "argument");
                try {
                    File source = OxAgentStore.resolveWorkspace(agent.id, path);
                    if (!source.exists() || !source.isFile()) {
                        return OxToolResult.failed("error: not found: " + path, "file_missing");
                    }
                    if (OxImageBudget.mimeOf(source.getName()) == null) {
                        return OxToolResult.failed("error: unsupported image type: " + path,
                                "unsupported_type");
                    }
                    // 压到模型能接收的尺寸，写到工作区的 .oxcache 下。
                    File cache = new File(OxAgentStore.resolveWorkspace(agent.id, "."), ".oxcache");
                    String base = source.getName().replaceAll("[^A-Za-z0-9._-]", "_");
                    File target = new File(cache, base + ".jpg");
                    OxImageBudget.Result prepared = OxImageBudget.prepare(source, target);
                    String summary = "image " + path + " (" + prepared.width + "x" + prepared.height
                            + ", " + prepared.bytes + " bytes, " + prepared.mime + ")";
                    // 图片路径单独带出去，不塞进 modelContent：tool 消息的
                    // content 只能是字符串，图片由运行时在下一轮注入。
                    return OxToolResult.succeededWithImage(summary, prepared.file.getAbsolutePath());
                } catch (java.io.IOException failure) {
                    return OxToolResult.failed("error: " + failure.getMessage(), "view_image");
                } catch (Throwable failure) {
                    return OxToolResult.failed("error: 读取图片失败: " + failure, "view_image");
                }
            }
        });

        register(new OxTool() {
            @Override public String name() { return "glob"; }
            @Override public String description() { return "Find files in this agent's workspace by glob pattern (*, ?, **). Results are sorted and capped."; }
            @Override public String defaultPolicy() { return POLICY_AUTO; }
            @Override public JSONObject parameters() { return schema(new String[]{"pattern"}); }
            @Override public String execute(JSONObject args) { return "use executeWithAgent"; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                try {
                    File root = OxAgentStore.resolveWorkspace(agent.id, ".");
                    List<String> hits = OxWorkspaceFiles.glob(root, args.optString("pattern", ""));
                    if (hits.isEmpty()) return OxToolResult.succeeded("no matches");
                    StringBuilder sb = new StringBuilder();
                    for (String hit : hits) sb.append(hit).append('\n');
                    return OxToolResult.succeeded(sb.toString().trim());
                } catch (java.io.IOException failure) {
                    return OxToolResult.failed("error: " + failure.getMessage(), "glob");
                } catch (Throwable failure) {
                    return OxToolResult.failed("error: 查找失败: " + failure, "glob");
                }
            }
        });

        register(new OxTool() {
            @Override public String name() { return "grep"; }
            @Override public String description() { return "Search text files in this agent's workspace by regex. Skips binary and oversized files; results are sorted and capped."; }
            @Override public String defaultPolicy() { return POLICY_AUTO; }
            @Override public JSONObject parameters() { return schema(new String[]{"query", "include"}); }
            @Override public String execute(JSONObject args) { return "use executeWithAgent"; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                try {
                    File root = OxAgentStore.resolveWorkspace(agent.id, ".");
                    List<OxWorkspaceFiles.Hit> hits = OxWorkspaceFiles.grep(
                            root, args.optString("query", ""), args.optString("include", ""));
                    return OxToolResult.succeeded(OxWorkspaceFiles.format(hits));
                } catch (java.io.IOException failure) {
                    return OxToolResult.failed("error: " + failure.getMessage(), "grep");
                } catch (Throwable failure) {
                    return OxToolResult.failed("error: 搜索失败: " + failure, "grep");
                }
            }
        });

        register(new OxTool() {
            @Override public String name() { return "notify"; }
            @Override public String description() { return "Show a short toast notification on the device."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"text"}); }
            @Override public String execute(JSONObject args) { return executeResultWithAgent(args,null).output; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                final String text = args.optString("text", "");
                OxRuntime.runOnUi(() ->
                        Toast.makeText(OxRuntime.app(), text, Toast.LENGTH_LONG).show());
                return OxToolResult.of(OxToolResult.State.ACCEPTED, "notified", "ui_dispatch");
            }
        });

        register(new OxTool() {
            @Override public String name() { return "open_url"; }
            @Override public String description() { return "Open an http(s) URL in the system browser."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"url"}); }
            @Override public String execute(JSONObject args) throws Exception {
                String url = args.optString("url", "").trim();
                if (!url.startsWith("http://") && !url.startsWith("https://")) throw new IllegalArgumentException("only http(s)");
                Intent i = new Intent(Intent.ACTION_VIEW, Uri.parse(url));
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                OxRuntime.app().startActivity(i);
                return "opened " + url;
            }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                String url = args.optString("url", "").trim();
                if (!url.startsWith("http://") && !url.startsWith("https://")) {
                    return OxToolResult.failed("error: only http(s)", "argument");
                }
                try {
                    Intent i = new Intent(Intent.ACTION_VIEW, Uri.parse(url));
                    i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                    OxRuntime.app().startActivity(i);
                } catch (Throwable failure) {
                    // 没有可处理 http(s) 的应用时会抛 ActivityNotFoundException。
                    return OxToolResult.failed("error: 无法打开链接: " + failure, "intent_dispatch");
                }
                // 系统接受了 Intent 只代表已派发，不代表浏览器真的加载成功。
                return OxToolResult.of(OxToolResult.State.ACCEPTED, "opened " + url, "intent_dispatch");
            }
        });

        register(new OxTool() {
            @Override public String name() { return "list_skills"; }
            @Override public String description() { return "List Operit SKILL.md packages found under Download/Operit/skills and Download/Operit2/skills."; }
            @Override public String defaultPolicy() { return POLICY_AUTO; }
            @Override public JSONObject parameters() { return schema(new String[0]); }
            @Override public String execute(JSONObject args) { return OxSkillStore.listJson(); }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                try {
                    // 空数组是正常结果：没装技能不等于读取失败。
                    return OxToolResult.succeeded(OxSkillStore.listJson());
                } catch (Throwable failure) {
                    return OxToolResult.failed("error: 读取技能列表失败: " + failure, "skill_list");
                }
            }
        });

        register(new OxTool() {
            @Override public String name() { return "read_skill"; }
            @Override public String description() { return "Read one Operit SKILL.md package by its name or folder id."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"name"}); }
            @Override public String execute(JSONObject args) { return OxSkillStore.read(args.optString("name", "")); }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                String name = args.optString("name", "").trim();
                if (name.isEmpty()) {
                    return OxToolResult.failed("error: name is required", "argument");
                }
                // OxSkillStore.read 用 "error: " 前缀表示失败。这是它自己的
                // 契约，不是靠标点猜：技能正文由 SKILL.md 提供，开头不会
                // 被这个前缀占用（read 只在参数缺失/找不到/读异常时返回它）。
                String out = OxSkillStore.read(name);
                if (out != null && out.startsWith("error: ")) {
                    return OxToolResult.failed(out, "skill_read");
                }
                return OxToolResult.succeeded(out == null ? "" : out);
            }
        });

        register(new OxTool() {
            @Override public String name() { return "ui_dump"; }
            @Override public String description() { return "Dump the active screen's accessibility tree (text, content descriptions, bounds, clickable flags). Requires the OrionekoX accessibility service."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[0]); }
            @Override public String execute(JSONObject args) { return executeResultWithAgent(args,null).output; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) { return OxAccessibilityService.dumpUiResult(); }
        });

        register(new OxTool() {
            @Override public String name() { return "app_open"; }
            @Override public String description() { return "Open an installed app by exact package name or part of its launcher label. Uses the launcher intent."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"package", "name"}); }
            @Override public String execute(JSONObject args) { return executeResultWithAgent(args,null).output; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                try {
                    String pkg = args.optString("package", "").trim();
                    String needle = args.optString("name", "").trim().toLowerCase();
                    if (pkg.isEmpty() && needle.isEmpty()) return OxToolResult.failed("error: package or name is required", "builtin_app_open");
                    android.content.pm.PackageManager pm = OxRuntime.app().getPackageManager();
                    Intent main = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER);
                    java.util.List<android.content.pm.ResolveInfo> apps = pm.queryIntentActivities(main, 0);
                    android.content.pm.ResolveInfo chosen = null;
                    android.content.pm.ResolveInfo contains = null;
                    for (android.content.pm.ResolveInfo ri : apps) {
                        if (ri.activityInfo == null) continue;
                        String p = ri.activityInfo.packageName;
                        if (!pkg.isEmpty() && pkg.equals(p)) {
                            chosen = ri;
                            break;
                        }
                        if (needle.isEmpty()) continue;
                        String label = ri.loadLabel(pm).toString().toLowerCase();
                        if (label.equals(needle)) {
                            chosen = ri;
                            break;
                        }
                        if (contains == null && (label.contains(needle) || p.toLowerCase().contains(needle))) {
                            contains = ri;
                        }
                    }
                    if (chosen == null) chosen = contains;
                    if (chosen == null) return OxToolResult.failed("error: app not found", "builtin_app_open");
                    Intent launch = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER);
                    launch.setComponent(new android.content.ComponentName(
                            chosen.activityInfo.packageName, chosen.activityInfo.name));
                    launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                    OxRuntime.app().startActivity(launch);
                    return OxToolResult.of(OxToolResult.State.ACCEPTED, "opened " + chosen.loadLabel(pm) + " (" + chosen.activityInfo.packageName + ")", "ui_dispatch");
                } catch (Throwable t) {
                    return OxToolResult.failed("error: " + t.getMessage(), "builtin_app_open");
                }
            }
        });

        register(new OxTool() {
            @Override public String name() { return "ui_tap"; }
            @Override public String description() { return "Tap a screen coordinate in pixels using the accessibility gesture API. Requires the accessibility service."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"x", "y"}); }
            @Override public String execute(JSONObject args) { return executeResultWithAgent(args,null).output; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                int x = intArg(args, "x"), y = intArg(args, "y");
                if (x < 0 || y < 0) return OxToolResult.failed("error: x and y are required", "builtin_ui_tap");
                return OxToolResult.decision(OxAccessibilityService.tap(x, y), OxToolResult.State.ACCEPTED, "tapped " + x + "," + y, "error: gesture dispatch failed or service disabled", "gesture_dispatch");
            }
        });

        register(new OxTool() {
            @Override public String name() { return "ui_long_press"; }
            @Override public String description() { return "Long-press a screen coordinate in pixels (default 900 ms) using the accessibility gesture API. Requires the accessibility service."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"x", "y", "duration_ms"}); }
            @Override public String execute(JSONObject args) { return executeResultWithAgent(args,null).output; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                int x = intArg(args, "x"), y = intArg(args, "y"), duration = intArg(args, "duration_ms");
                if (x < 0 || y < 0) return OxToolResult.failed("error: x and y are required", "builtin_ui_long_press");
                return OxToolResult.decision(OxAccessibilityService.longPress(x, y, duration > 0 ? duration : 900), OxToolResult.State.ACCEPTED, "long-pressed " + x + "," + y, "error: gesture dispatch failed or service disabled", "gesture_dispatch");
            }
        });

        register(new OxTool() {
            @Override public String name() { return "ui_swipe"; }
            @Override public String description() { return "Swipe from one screen coordinate to another in pixels. Optional duration_ms (50-2000). Requires the accessibility service."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"x1", "y1", "x2", "y2"}); }
            @Override public String execute(JSONObject args) { return executeResultWithAgent(args,null).output; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                int x1 = intArg(args, "x1"), y1 = intArg(args, "y1"), x2 = intArg(args, "x2"), y2 = intArg(args, "y2");
                int duration = intArg(args, "duration_ms");
                if (x1 < 0 || y1 < 0 || x2 < 0 || y2 < 0) return OxToolResult.failed("error: coordinates are required", "builtin_ui_swipe");
                return OxToolResult.decision(OxAccessibilityService.swipe(x1, y1, x2, y2, duration > 0 ? duration : 300), OxToolResult.State.ACCEPTED, "swiped", "error: gesture dispatch failed or service disabled", "gesture_dispatch");
            }
        });

        register(new OxTool() {
            @Override public String name() { return "ui_key"; }
            @Override public String description() { return "Press a global navigation key: back, home, recents, notifications, quick_settings or power. Requires the accessibility service."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"key"}); }
            @Override public String execute(JSONObject args) { return executeResultWithAgent(args,null).output; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                String key = args.optString("key", "");
                return OxToolResult.decision(OxAccessibilityService.globalAction(key), OxToolResult.State.ACCEPTED, "pressed " + key, "error: unknown key or service disabled", "global_action");
            }
        });

        register(new OxTool() {
            @Override public String name() { return "ui_tap_text"; }
            @Override public String description() { return "Find a visible text or content description on screen and click it. Case-insensitive substring match. Requires the accessibility service."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"text"}); }
            @Override public String execute(JSONObject args) { return executeResultWithAgent(args,null).output; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                String text = args.optString("text", "").trim();
                if (text.isEmpty()) return OxToolResult.failed("error: text is required", "builtin_ui_tap_text");
                return OxAccessibilityService.tapTextResult(text);
            }
        });

        register(new OxTool() {
            @Override public String name() { return "ui_long_press_text"; }
            @Override public String description() { return "Find visible text or content description and long-press its center (default 900 ms), useful for application context menus. Requires the accessibility service."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"text", "duration_ms"}); }
            @Override public String execute(JSONObject args) { return executeResultWithAgent(args,null).output; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                String text = args.optString("text", "").trim();
                if (text.isEmpty()) return OxToolResult.failed("error: text is required", "builtin_ui_long_press_text");
                return OxAccessibilityService.longPressTextResult(text, intArg(args, "duration_ms"));
            }
        });

        register(new OxTool() {
            @Override public String name() { return "ui_wait_text"; }
            @Override public String description() { return "Wait up to timeout_ms (default 5000, max 15000) for visible text or a content description to appear. Returns the label and bounds, or a timeout message."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"text", "timeout_ms"}); }
            @Override public String execute(JSONObject args) { return executeResultWithAgent(args,null).output; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                String text = args.optString("text", "").trim();
                if (text.isEmpty()) return OxToolResult.failed("error: text is required", "builtin_ui_wait_text");
                return OxAccessibilityService.waitForTextResult(text, intArg(args, "timeout_ms"));
            }
        });

        register(new OxTool() {
            @Override public String name() { return "ui_input_text"; }
            @Override public String description() { return "Type text into the focused or first editable field. Optional target selects a field by visible text, content description or hint."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"text", "target"}); }
            @Override public String execute(JSONObject args) { return executeResultWithAgent(args,null).output; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                if (!args.has("text")) return OxToolResult.failed("error: text is required", "builtin_ui_input_text");
                return OxAccessibilityService.inputTextResult(args.optString("target", ""), args.optString("text", ""));
            }
        });

        register(new OxTool() {
            @Override public String name() { return "ui_find_text"; }
            @Override public String description() { return "Find visible text by scrolling the active scrollable container up to max_scrolls times. Set direction=backward to scroll up. Returns label, bounds and clickable flag without clicking."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"text", "max_scrolls", "direction"}); }
            @Override public String execute(JSONObject args) { return executeResultWithAgent(args,null).output; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                String text = args.optString("text", "").trim();
                if (text.isEmpty()) return OxToolResult.failed("error: text is required", "builtin_ui_find_text");
                int max = intArg(args, "max_scrolls");
                boolean backward = "backward".equalsIgnoreCase(args.optString("direction", ""));
                return OxAccessibilityService.findTextScrolledResult(text, max > 0 ? max : 5, false, backward);
            }
        });

        register(new OxTool() {
            @Override public String name() { return "ui_scroll_tap_text"; }
            @Override public String description() { return "Scroll the active container until the text is found, then click it. max_scrolls defaults to 5; direction=backward scrolls up."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"text", "max_scrolls", "direction"}); }
            @Override public String execute(JSONObject args) { return executeResultWithAgent(args,null).output; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                String text = args.optString("text", "").trim();
                if (text.isEmpty()) return OxToolResult.failed("error: text is required", "builtin_ui_scroll_tap_text");
                int max = intArg(args, "max_scrolls");
                boolean backward = "backward".equalsIgnoreCase(args.optString("direction", ""));
                return OxAccessibilityService.findTextScrolledResult(text, max > 0 ? max : 5, true, backward);
            }
        });

        register(new OxTool() {
            @Override public String name() { return "ui_ocr"; }
            @Override public String description() { return "Take the current screen and run on-device text recognition. Returns recognized text blocks with approximate bounds. Requires the accessibility service and Google Play Services OCR."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[0]); }
            @Override public String execute(JSONObject args) { return executeResultWithAgent(args,null).output; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
                OxToolResult shot=OxAccessibilityService.screenshotResult();
                if(shot.state!=OxToolResult.State.SUCCEEDED)return shot;
                String path=shot.output;
                android.graphics.Bitmap bitmap = android.graphics.BitmapFactory.decodeFile(path);
                if (bitmap == null) return OxToolResult.failed("error: could not decode screenshot", "builtin_ui_ocr");
                com.google.android.gms.vision.text.TextRecognizer recognizer = null;
                try {
                    recognizer = new com.google.android.gms.vision.text.TextRecognizer.Builder(OxRuntime.app()).build();
                    if (!recognizer.isOperational()) {
                        return OxToolResult.failed("error: OCR model is not available yet (Google Play Services may still be downloading it)", "builtin_ui_ocr");
                    }
                    com.google.android.gms.vision.Frame frame = new com.google.android.gms.vision.Frame.Builder().setBitmap(bitmap).build();
                    android.util.SparseArray<com.google.android.gms.vision.text.TextBlock> blocks = recognizer.detect(frame);
                    StringBuilder sb = new StringBuilder();
                    for (int i = 0; i < blocks.size(); i++) {
                        com.google.android.gms.vision.text.TextBlock block = blocks.valueAt(i);
                        if (block == null) continue;
                        android.graphics.Rect r = block.getBoundingBox();
                        if (sb.length() > 0) sb.append('\n');
                        sb.append(block.getValue());
                        if (r != null) sb.append(" [").append(r.left).append(',').append(r.top).append("][").append(r.right).append(',').append(r.bottom).append(']');
                        if (sb.length() > 8000) break;
                    }
                    return OxToolResult.of(OxToolResult.State.SUCCEEDED, sb.length() == 0 ? "(no text recognized)" : sb.toString(), "ocr_result");
                } catch (Throwable t) {
                    return OxToolResult.failed("error: " + (t.getMessage() == null ? t.getClass().getSimpleName() : t.getMessage()), "builtin_ui_ocr");
                } finally {
                    if (recognizer != null) recognizer.release();
                    bitmap.recycle();
                }
            }
        });

        register(new OxTool() {
            @Override public String name() { return "ui_screenshot"; }
            @Override public String description() { return "Capture the current screen to a PNG in the app's oxauto folder and return the absolute path. Requires Android 11+ and the accessibility service."; }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[0]); }
            @Override public String execute(JSONObject args) { return executeResultWithAgent(args,null).output; }
            @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) { return OxAccessibilityService.screenshotResult(); }
        });

        // ── M6.1：Skill references 渐进按需读取（只读 + canonical 边界） ──
        register(new OxTool() {
            @Override public String name() { return "skill_read_ref"; }
            @Override public String description() {
                return "Read a reference file under a skill's references/ directory (progressive disclosure). Read-only.";
            }
            @Override public String defaultPolicy() { return POLICY_AUTO; }
            @Override public JSONObject parameters() { return schema(new String[]{"skill", "path"}); }
            @Override public String execute(JSONObject args) {
                return executeResultWithAgent(args, null).output;
            }
            @Override public OxToolResult executeResultWithAgent(JSONObject args, OxAgent agent) {
                String skill = args == null ? "" : args.optString("skill", "").trim();
                String path = args == null ? "" : args.optString("path", "").trim();
                String out = OxSkillStore.readReference(skill, path);
                if (out.startsWith("error:")) {
                    return OxToolResult.failed(out, "skill_read_ref");
                }
                return OxToolResult.succeeded(out);
            }
        });

        // ── M6.2 / Q9=A：受控内置天气只读工具（不操作第三方天气 App UI，不编造城市与天气） ──
        register(new OxTool() {
            @Override public String name() { return "weather_get"; }
            @Override public String description() {
                return "Read-only weather query via built-in Open-Meteo or configured OpenWeather key. Optional 'city' parameter; falls back to user's saved city/location.";
            }
            @Override public String defaultPolicy() { return POLICY_AUTO; }
            @Override public JSONObject parameters() { return schema(new String[0]); }
            @Override public String execute(JSONObject args) {
                return executeResultWithAgent(args, null).output;
            }
            @Override public OxToolResult executeResultWithAgent(JSONObject args, OxAgent agent) {
                android.content.Context ctx = OxRuntime.appOrNull();
                if (ctx == null) {
                    return OxToolResult.failed("error: runtime context unavailable", "weather_get");
                }
                String city = args == null ? "" : args.optString("city", "").trim();
                boolean bg = OxToolSecurityGate.isCurrentThreadUnattended();
                OxWeather.Snapshot snap = OxWeather.queryControlled(ctx, city, bg);
                if (snap.reading.state != OxWeather.State.OK) {
                    return OxToolResult.failed(
                            "error: weather unavailable (" + snap.reading.state.name()
                                    + (snap.reading.city.isEmpty() ? "" : " for " + snap.reading.city) + ")",
                            "weather_get");
                }
                return OxToolResult.succeeded(snap.toJson().toString());
            }
        });

        // ── M6.3 / Q9=A：应用内信箱草稿工具（与外发邮件彻底分离，仅写入本地 letter.json 草稿） ──
        register(new OxTool() {
            @Override public String name() { return "letter_draft"; }
            @Override public String description() {
                return "Create an in-app letter draft in the user's local letterbox (files/oxcards/letter.json). Never sends external email.";
            }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"title", "body"}); }
            @Override public String execute(JSONObject args) {
                return executeResultWithAgent(args, null).output;
            }
            @Override public OxToolResult executeResultWithAgent(JSONObject args, OxAgent agent) {
                String title = args == null ? "" : args.optString("title", "").trim();
                String body = args == null ? "" : args.optString("body", "").trim();
                if (title.isEmpty() && body.isEmpty()) {
                    return OxToolResult.failed("error: title and body cannot both be empty", "letter_draft");
                }
                boolean autoGen = OxToolSecurityGate.isCurrentThreadUnattended();
                String id = OxLetterBox.createDraft(title, body, autoGen);
                if (id.isEmpty()) {
                    return OxToolResult.failed("error: failed to persist letter draft", "letter_draft");
                }
                return OxToolResult.succeeded("saved_in_app_letter_draft: id=" + id);
            }
        });

        // ── M6.3 / Q9=A：对外邮件强审批门工具（前台弹窗展示收件人/主题/正文/附件并校验 SHA-256 摘要，禁后台外发） ──
        register(new OxTool() {
            @Override public String name() { return "email_send_external"; }
            @Override public String description() {
                return "Prepare an external email and show an interactive confirmation dialog displaying recipient, subject, body, and attachments before opening the system email client.";
            }
            @Override public String defaultPolicy() { return POLICY_ASK; }
            @Override public JSONObject parameters() { return schema(new String[]{"to", "subject", "body"}); }
            @Override public String execute(JSONObject args) {
                return executeResultWithAgent(args, null).output;
            }
            @Override public OxToolResult executeResultWithAgent(JSONObject args, OxAgent agent) {
                if (OxToolSecurityGate.isCurrentThreadUnattended()) {
                    return OxToolResult.denied("blocked_unattended_email", "unattended_gate");
                }
                String to = args == null ? "" : args.optString("to", "");
                String subject = args == null ? "" : args.optString("subject", "");
                String body = args == null ? "" : args.optString("body", "");
                java.util.List<String> att = new java.util.ArrayList<>();
                if (args != null && args.has("attachments")) {
                    org.json.JSONArray arr = args.optJSONArray("attachments");
                    if (arr != null) {
                        for (int i = 0; i < arr.length(); i++) {
                            String item = arr.optString(i, "").trim();
                            if (!item.isEmpty()) att.add(item);
                        }
                    }
                }
                return OxEmailApprovalGate.confirmAndSendViaSystemMail(to, subject, body, att);
            }
        });
    }

    private static int intArg(JSONObject args, String key) {
        if (args == null) return -1;
        Object value = args.opt(key);
        if (value instanceof Number) return ((Number) value).intValue();
        if (value != null) {
            try {
                return Integer.parseInt(value.toString().trim());
            } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxBuiltinTools", "操作失败", t);
            }
        }
        return -1;
    }

    private static JSONObject schema(String[] requiredProps) {
        JSONObject s = new JSONObject();
        try {
            s.put("type", "object");
            JSONObject props = new JSONObject();
            for (String p : requiredProps) {
                props.put(p, new JSONObject().put("type", "string"));
            }
            s.put("properties", props);
            JSONArray req = new JSONArray();
            for (String p : requiredProps) req.put(p);
            if (requiredProps.length > 0) s.put("required", req);
        } catch (Exception t) {
            org.telegram.ox.OxLog.e("OxBuiltinTools", "解析 JSON 失败", t);
        }
        return s;
    }
}
