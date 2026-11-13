package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import android.content.Context;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;

// Persists agents under filesDir/oxagents/<id>/{agent.json, AGENTS.md, chat.json}.
// Plain JSON for alpha; M3 moves secrets into the encrypted Vault.
public class OxAgentStore {

    private static final String TAG = "OxAgentStore";
    private static volatile Boolean seeded;
    @Nullable private static volatile File testRootOverride;

    /** 供纯 JVM 单元测试注入临时目录，隔离真实磁盘数据。 */
    public static void setTestRoot(@Nullable File dir) {
        testRootOverride = dir;
        if (dir == null) seeded = null;
    }

    public static File root() {
        File override = testRootOverride;
        if (override != null) {
            if (!override.exists()) override.mkdirs();
            return override;
        }
        File f = new File(OxRuntime.app().getFilesDir(), "oxagents");
        if (!f.exists()) {
            f.mkdirs();
        }
        return f;
    }

    private static File agentDir(String id) {
        return new File(root(), id);
    }

    public static final String DEFAULT_AGENT_ID = "ox";

    public static synchronized void seedBuiltInsIfNeeded() {
        if (seeded != null) return;
        seeded = true;
        try {
            Context ctx = OxRuntime.appOrNull();
            // 补齐主默认通用对话 Agent（ox），不覆盖已有数据，兼容老用户原地升级
            if (!agentDir(DEFAULT_AGENT_ID).exists()) {
                OxAgent ox = new OxAgent();
                ox.id = DEFAULT_AGENT_ID;
                ox.name = "Ox 助手";
                ox.emoji = "✨";
                ox.builtIn = true;
                ox.pinned = true;
                ox.providerId = "deepseek";
                ox.baseUrl = "";
                ox.model = "";
                ox.agentsMd = "# Ox 助手\n\n你是 OrionekoX 本地优先的智能助手，回答清晰、诚实、直接。";
                saveAgent(ox);
            }
            if (ctx == null || agentDir("echo").exists()) return;

            OxAgent echo = new OxAgent();
            echo.id = "echo"; echo.name = ctx.getString(ctx.getResources().getIdentifier("OxAgentEchoName", "string", ctx.getPackageName()));
            echo.emoji = "🔁";
            echo.builtIn = true;
            echo.agentsMd = "# Echo Assistant\n\nYou are a friendly offline assistant. You cannot reach any model backend, so you reply in echo mode.";
            saveAgent(echo);

            OxAgent translator = new OxAgent();
            translator.id = "translator"; translator.name = ctx.getString(ctx.getResources().getIdentifier("OxAgentTranslatorName", "string", ctx.getPackageName()));
            translator.emoji = "🌐";
            translator.builtIn = true;
            translator.providerId = "deepseek";
            translator.baseUrl = "https://api.deepseek.com";
            translator.model = "deepseek-chat";
            translator.agentsMd = "# Translator\n\nYou are a professional translator. Detect the input language and translate it into:\n- English if it is Chinese\n- Simplified Chinese otherwise\n\nOutput ONLY the translation, no explanations.";
            saveAgent(translator);

            OxAgent summarizer = new OxAgent();
            summarizer.id = "summarizer"; summarizer.name = ctx.getString(ctx.getResources().getIdentifier("OxAgentSummarizerName", "string", ctx.getPackageName()));
            summarizer.emoji = "📝";
            summarizer.builtIn = true;
            summarizer.providerId = "deepseek";
            summarizer.baseUrl = "https://api.deepseek.com";
            summarizer.model = "deepseek-chat";
            // H-06：清掉 Telegram 遗留内容。
            //
            // 原来这段让 Agent 调 tg_list_chats / tg_read_chat——那是
            // Telegram 客户端时代的工具，现在没有这两个工具了。
            summarizer.agentsMd = "# Summarizer\n\n"
                + "You summarize content for the user in Simplified Chinese.\n\n"
                + "Summarize into 3-5 bullet points plus one line of overall sentiment. "
                + "Cite the source when a point depends on a single item.\n\n"
                + "If the user pastes text, summarize it directly - no tools needed.";
            saveAgent(summarizer);
        } catch (Throwable t) {
            OxRuntime.e(TAG, t);
        }
    }

    /**
     * 解析当前活跃默认对话 Agent（Q1=A / LIVE01）。
     *
     * <p>优先级：
     * <ol>
     *   <li>用户/引导显式选中的 {@link OxMode#getActiveAgentId()}（且未归档）</li>
     *   <li>已有真实对话记录（{@code chat.json} 最近修改）或已配专属 Key 的 Agent（兼容原地升级）</li>
     *   <li>内置主助手 {@code ox}</li>
     *   <li>第一个非归档 Agent</li>
     * </ol>
     */
    @Nullable
    public static OxAgent resolveActiveAgent() {
        List<OxAgent> all = listAgents();
        if (all.isEmpty()) return null;
        String activeId = OxMode.getActiveAgentId();
        if (!activeId.isEmpty()) {
            for (OxAgent a : all) {
                if (!a.archived && activeId.equals(a.id)) return a;
            }
        }
        OxAgent latestChatted = null;
        long latestMtime = 0L;
        OxAgent configured = null;
        for (OxAgent a : all) {
            if (a.archived) continue;
            File chatFile = new File(agentDir(a.id), "chat.json");
            if (chatFile.isFile() && chatFile.length() > 4 && chatFile.lastModified() > latestMtime) {
                latestMtime = chatFile.lastModified();
                latestChatted = a;
            }
            if (configured == null && a.apiKey != null && !a.apiKey.trim().isEmpty()) {
                configured = a;
            }
        }
        if (latestChatted != null) return latestChatted;
        if (configured != null) return configured;
        for (OxAgent a : all) {
            if (!a.archived && DEFAULT_AGENT_ID.equals(a.id)) return a;
        }
        for (OxAgent a : all) {
            if (!a.archived) return a;
        }
        return all.get(0);
    }

    /** 该 Agent 是否已有持久化对话条目（区分真实对话与新装空态）。 */
    public static boolean hasChatHistory(@Nullable String agentId) {
        if (agentId == null || agentId.isEmpty()) return false;
        try {
            File f = new File(agentDir(agentId), "chat.json");
            if (!f.isFile() || f.length() <= 2) return false;
            JSONArray arr = new JSONArray(readFile(f));
            return arr.length() > 0;
        } catch (Throwable t) {
            return false;
        }
    }

    public static List<OxAgent> listAgents() {
        seedBuiltInsIfNeeded();
        List<OxAgent> out = new ArrayList<>();
        File[] dirs = root().listFiles();
        if (dirs != null) {
            for (File d : dirs) {
                if (!d.isDirectory()) continue;
                OxAgent a = loadAgent(d.getName());
                if (a != null) out.add(a);
            }
        }
        out.sort((x, y) -> {
            if (x.archived != y.archived) return x.archived ? 1 : -1;
            if (x.pinned != y.pinned) return x.pinned ? -1 : 1;
            int b = Boolean.compare(x.builtIn, y.builtIn);
            if (b != 0) return b;
            String nx = x.name == null ? "" : x.name;
            String ny = y.name == null ? "" : y.name;
            return nx.compareToIgnoreCase(ny);
        });
        return out;
    }

    /**
     * 按合成 Telegram id 找 Agent。
     *
     * <p>原来这个查询在 {@code OxAgentsBridge.agentByTgId} 里。L3 会删掉
     * 那个类，而 {@code OxChatTheme} 还要按 dialogId 找 Agent 的皮肤覆盖，
     * 所以把纯数据查询搬到这里。
     *
     * @return 找到返回 Agent，找不到返回 null
     */
    @Nullable
    public static OxAgent findByTgId(long tgId) {
        if (tgId == 0) return null;
        try {
            for (OxAgent a : listAgents()) {
                if (a != null && a.tgId == tgId) return a;
            }
        } catch (Throwable t) {
            OxRuntime.e(TAG, t);
        }
        return null;
    }

    public static OxAgent loadAgent(String id) {
        try {
            File f = new File(agentDir(id), "agent.json");
            if (!f.exists()) return null;
            JSONObject o = new JSONObject(readFile(f));
            OxAgent a = OxAgent.fromJson(o);
            a.apiKey = OxVault.unwrap(a.apiKey);
            a.harnessToken = OxVault.unwrap(a.harnessToken);
            // M4.18：AGENTS.md 比 agent.json 新，说明用户在应用外手改过这个文件。
            // 文件和 field 是两个副本，此时以文件为准，避免下次保存把用户手写内容覆盖掉。
            try {
                File agentsFile = new File(agentDir(id), "AGENTS.md");
                if (agentsFile.isFile() && agentsFile.lastModified() > f.lastModified()) {
                    String text = readFile(agentsFile);
                    if (!text.trim().isEmpty()) a.agentsMd = text;
                }
            } catch (Throwable t) {
                OxRuntime.e(TAG + ".loadAgent", t);
            }
            return a;
        } catch (Exception e) {
            OxRuntime.e(TAG, e);
            return null;
        }
    }

    /**
     * 保存 Agent。
     *
     * <p>M3.5：返回是否真的写盘成功——界面只在成功时提示，并且只在这里
     * 发布身份变更事件，保证「失败不提示成功」和四处显示同步。
     */
    public static boolean saveAgent(OxAgent a) {
        try {
            File dir = agentDir(a.id);
            dir.mkdirs();
            // Vault: wrap the API key for storage, in-memory copy stays plaintext.
            String live = a.apiKey;
            if (live != null && !live.isEmpty() && !OxVault.isWrapped(live)) {
                String wrapped = OxVault.wrap(live);
                if (wrapped != null) {
                    a.apiKey = wrapped;
                }
            }
            String liveHarness = a.harnessToken;
            if (liveHarness != null && !liveHarness.isEmpty()
                    && !OxVault.isWrapped(liveHarness)) {
                String wrapped = OxVault.wrap(liveHarness);
                if (wrapped != null) {
                    a.harnessToken = wrapped;
                }
            }
            // M4.18：新 Agent 的 AGENTS.md 不存在时铺一份中性模板。
            // 必须在写 agent.json **之前**确定内容，否则模板只落到文件、运行时消费的
            // agentsMd 字段仍是空串（实测过：文件有模板但 agent.json 的 agents_md 为空）。
            // 文件已存在则一律不动——用户手写内容不覆盖。
            File agentsFile = new File(dir, "AGENTS.md");
            if (OxFileTemplates.shouldSeed(agentsFile)
                    && (a.agentsMd == null || a.agentsMd.trim().isEmpty())) {
                a.agentsMd = OxFileTemplates.agentsMd(a.name);
            }
            writeFile(new File(dir, "agent.json"), a.toJson().toString());
            a.apiKey = live;
            a.harnessToken = liveHarness;
            writeFile(agentsFile, a.agentsMd == null ? "" : a.agentsMd);
            try {
                OxIdentityEvents.publishAgent(a);
            } catch (Throwable t) {
                OxRuntime.e(TAG, t);
            }
            return true;
        } catch (Exception e) {
            OxRuntime.e(TAG, e);
            return false;
        }
    }

    /**
     * M-03：只保存 persona，不碰 agentsMd。
     *
     * <p>用户手写的 AGENTS.md 不能被程序改——这是硬约束。
     * 这个方法只写 {@code agent.json} 里的 {@code persona} 字段，
     * 不重写 {@code AGENTS.md} 文件。
     *
     * <p>同步写 + fsync，不用 apply()。
     */
    public static void savePersona(@NonNull String id, @Nullable JSONObject persona) {
        try {
            File dir = agentDir(id);
            dir.mkdirs();
            File f = new File(dir, "agent.json");
            // 读现有 JSON，只改 persona 字段
            JSONObject o;
            if (f.exists()) {
                String raw = readFile(f);
                o = new JSONObject(raw);
            } else {
                o = new JSONObject();
                o.put("spec", OxAgent.SPEC);
                o.put("id", id);
            }
            if (persona == null) {
                o.remove("persona");
            } else {
                o.put("persona", persona);
            }
            writeFile(f, o.toString());
            // 注意：不写 AGENTS.md —— 那是用户手写的，程序不能动
        } catch (Exception e) {
            OxRuntime.e(TAG + ".savePersona", e);
        }
    }

    public static void deleteAgent(String id) {
        // Agents may carry subdirectories (media/), so remove the whole tree;
        // otherwise a half-deleted folder survives with no agent.json.
        deleteRecursive(agentDir(id));
    }

    /**
     * M4.14：带引用清理的原子删除。
     *
     * <p>只删目录会留下孤儿：群成员里还有这个 id、草稿文件还在、记忆库里还有它的行、
     * 活跃 Agent 可能指向它。这里按「先把目录改名到临时名 → 清引用 → 删临时目录」执行，
     * 中途任何一步抛错都会把目录改回来，尽量做到「要么删干净，要么保持原样」。
     *
     * @return 成功为 true；失败时返回 false 并尽量回滚
     */
    public static synchronized boolean deleteAgentWithRefs(@Nullable Context context, @NonNull String id) {
        File dir = agentDir(id);
        if (!dir.exists()) return false;
        File trash = new File(root(), id + ".deleting");
        boolean moved = false;
        try {
            if (trash.exists()) deleteRecursive(trash);
            moved = dir.renameTo(trash);
            if (!moved) return false;

            // 1) 群成员引用
            try {
                for (Long chatId : OxGroupStore.chatIds()) {
                    if (OxGroupStore.agentIds(chatId).contains(id)) {
                        OxGroupStore.removeAgent(chatId, id);
                    }
                }
            } catch (Throwable t) {
                OxRuntime.e("OxAgentStore.deleteAgentWithRefs", t);
            }
            // 2) 会话草稿
            try {
                if (context != null) OxDrafts.clear(context, id);
            } catch (Throwable t) {
                OxRuntime.e("OxAgentStore.deleteAgentWithRefs", t);
            }
            // 3) 记忆库与派生表
            try {
                OxMemoryStore.clear(id);
            } catch (Throwable t) {
                OxRuntime.e("OxAgentStore.deleteAgentWithRefs", t);
            }
            // 4) 活跃 Agent 不能指向已删对象
            try {
                if (id.equals(OxMode.getActiveAgentId())) {
                    OxAgent fallback = resolveActiveAgent();
                    OxMode.setActiveAgentId(fallback == null ? DEFAULT_AGENT_ID : fallback.id);
                }
            } catch (Throwable t) {
                OxRuntime.e("OxAgentStore.deleteAgentWithRefs", t);
            }
            // 5) 真正落地删除
            deleteRecursive(trash);
            return !dir.exists();
        } catch (Throwable t) {
            OxRuntime.e("OxAgentStore.deleteAgentWithRefs", t);
            if (moved && !dir.exists()) {
                try {
                    trash.renameTo(dir);
                } catch (Throwable ignored) { }
            }
            return false;
        }
    }

    private static void deleteRecursive(File f) {
        File[] children = f.listFiles();
        if (children != null) {
            for (File child : children) deleteRecursive(child);
        }
        f.delete();
    }

    public static synchronized List<OxChatEntry> loadChat(String id) {
        try {
            return loadChatChecked(id);
        } catch (Exception e) {
            OxRuntime.e(TAG, e);
            return new ArrayList<>();
        }
    }

    /** Removes the first chat entry matching ts+role (used by OxUI delete). */
    public static synchronized boolean removeChatEntry(String id, long ts, String role) {
        try {
            List<OxChatEntry> chat = loadChat(id);
            for (int i = 0; i < chat.size(); i++) {
                OxChatEntry e = chat.get(i);
                if (e.ts == ts && (role == null || role.equals(e.role))) {
                    chat.remove(i);
                    saveChat(id, chat);
                    return true;
                }
            }
        } catch (Throwable t) {
            OxRuntime.e("OxAgentStore.removeChatEntry", t);
        }
        return false;
    }

    /** Replaces the content of the first entry matching ts+role (OxUI edit). */
    public static synchronized boolean updateChatEntry(String id, long ts, String role, String content) {
        if (content == null || content.trim().isEmpty()) return false;
        try {
            List<OxChatEntry> chat = loadChat(id);
            for (int i = 0; i < chat.size(); i++) {
                OxChatEntry e = chat.get(i);
                if (e.ts == ts && (role == null || role.equals(e.role))) {
                    e.content = content;
                    e.edited = true;
                    saveChat(id, chat);
                    return true;
                }
            }
        } catch (Throwable t) {
            OxRuntime.e("OxAgentStore.updateChatEntry", t);
        }
        return false;
    }

    /** Sets or clears the single local reaction on the ts+role entry. */
    public static synchronized boolean updateReaction(String id, long ts, String role, String reaction) {
        try {
            List<OxChatEntry> chat = loadChat(id);
            for (int i = 0; i < chat.size(); i++) {
                OxChatEntry e = chat.get(i);
                if (e.ts == ts && (role == null || role.equals(e.role))) {
                    e.reaction = reaction == null || reaction.isEmpty() ? null : reaction;
                    saveChat(id, chat);
                    return true;
                }
            }
        } catch (Throwable t) {
            OxRuntime.e("OxAgentStore.updateReaction", t);
        }
        return false;
    }

    public static synchronized void saveChat(String id, List<OxChatEntry> chat) {
        try {
            File dir = agentDir(id);
            dir.mkdirs();
            writeFile(new File(dir, "chat.json"), OxChatEntry.toJsonArray(chat).toString());
        } catch (Exception e) {
            OxRuntime.e(TAG, e);
        }
    }

    /** An append failure must not turn an unreadable history into an empty new file. */
    public static synchronized boolean appendChatChecked(String id, OxChatEntry entry) {
        return mutateChatChecked(id,all->{
            if(entry.id!=null)for(OxChatEntry old:all)if(entry.id.equals(old.id)){
                if(!java.util.Objects.equals(old.role,entry.role)||!java.util.Objects.equals(old.content,entry.content)
                        ||!java.util.Objects.equals(old.filePath,entry.filePath)||!java.util.Objects.equals(old.imagePath,entry.imagePath))
                    throw new IOException("message id already belongs to another entry");
                return;
            }
            all.add(entry);
        });
    }

    public interface ChatMutation extends OxChatJournal.Mutation { }

    private static File chatFileChecked(String id)throws IOException{
        File base=root().getCanonicalFile(),dir=agentDir(id).getCanonicalFile();
        if(!dir.getPath().startsWith(base.getPath()+File.separator))throw new IOException("invalid agent directory");
        return new File(dir,"chat.json");
    }
    public static synchronized List<OxChatEntry> loadChatChecked(String id)throws Exception{
        return OxChatJournal.read(chatFileChecked(id));
    }
    public static synchronized boolean mutateChatChecked(String id,ChatMutation mutation){
        try{return OxChatJournal.update(chatFileChecked(id),mutation);}
        catch(Exception failure){OxRuntime.e("OxAgentStore.mutateChatChecked",failure);return false;}
    }

    private static String readFile(File f) throws IOException {
        try (FileInputStream in = new FileInputStream(f)) {
            byte[] buf = new byte[(int) f.length()];
            int read = in.read(buf);
            return new String(buf, 0, Math.max(read, 0), StandardCharsets.UTF_8);
        }
    }

    /**
     * 写文件并 fsync。
     *
     * <p>M-03：用同步写而不是 {@code SharedPreferences.apply()}——后者是异步的，
     * 进程被杀会丢数据（{@code OxGroupStore} 踩过这个坑）。这里连 fsync 一起做，
     * 掉电也不丢。
     */
    private static void writeFile(File f, String s) throws IOException {
        try (FileOutputStream out = new FileOutputStream(f)) {
            out.write(s.getBytes(StandardCharsets.UTF_8));
            out.flush();
            out.getFD().sync();
        }
    }

    // ---------------- long-term memory + workspace ----------------

    public static File memoryFile(String id) {
        return new File(agentDir(id), "memory.txt");
    }

    public static synchronized void appendMemory(String id, String text) {
        try {
            if (text == null) return;
            text = text.trim();
            if (text.isEmpty()) return;
            File dir = agentDir(id);
            dir.mkdirs();
            String line = new java.text.SimpleDateFormat("yyyy-MM-dd HH:mm", java.util.Locale.US).format(new java.util.Date())
                    + "  " + text.replace('\n', ' ').trim() + "\n";
            java.io.FileOutputStream out = new java.io.FileOutputStream(memoryFile(id), true);
            out.write(line.getBytes(StandardCharsets.UTF_8));
            out.close();
        } catch (Exception e) {
            OxRuntime.e(TAG, e);
        }
    }

    public static synchronized String loadMemory(String id, int maxChars) {
        try {
            File f = memoryFile(id);
            if (!f.exists()) return "";
            String all = readFile(f);
            if (all.length() <= maxChars) return all;
            return all.substring(all.length() - maxChars);
        } catch (Exception e) {
            return "";
        }
    }

    public static synchronized void saveMemory(String id, String content) {
        try {
            File dir = agentDir(id);
            dir.mkdirs();
            try (java.io.FileOutputStream out = new java.io.FileOutputStream(memoryFile(id))) {
                out.write((content == null ? "" : content).getBytes(StandardCharsets.UTF_8));
            }
        } catch (Exception e) {
            OxRuntime.e(TAG, e);
        }
    }

    public static synchronized String searchMemory(String id, String query, int maxResults) {
        try {
            File f = memoryFile(id);
            if (!f.exists()) return "";
            String q = query == null ? "" : query.trim().toLowerCase();
            StringBuilder sb = new StringBuilder();
            int n = 0;
            for (String line : readFile(f).split("\n")) {
                if (q.isEmpty() || line.toLowerCase().contains(q)) {
                    sb.append(line).append('\n');
                    if (++n >= maxResults) break;
                }
            }
            return sb.toString().trim();
        } catch (Exception e) {
            return "";
        }
    }

    public static File workspaceDir(String id) {
        File f = new File(OxRuntime.app().getFilesDir(), "oxworkspace/" + id);
        if (!f.exists()) f.mkdirs();
        return f;
    }

    /** Read-only lookup for callers that must not create empty workspace dirs. */
    public static File workspaceDirIfExists(String id) {
        if (id == null || id.isEmpty()) return null;
        File f = new File(OxRuntime.app().getFilesDir(), "oxworkspace/" + id);
        return f.isDirectory() ? f : null;
    }

    public static File resolveWorkspace(String id, String path) throws IOException {
        File base = workspaceDir(id).getCanonicalFile();
        String p = path == null ? "" : path.trim();
        if (p.isEmpty()) p = ".";
        File f = new File(base, p).getCanonicalFile();
        String bp = base.getPath();
        if (!f.getPath().equals(bp) && !f.getPath().startsWith(bp + File.separator)) {
            throw new IOException("path escapes the agent workspace");
        }
        return f;
    }

}
