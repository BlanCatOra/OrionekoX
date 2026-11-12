package org.telegram.ox;

import org.telegram.ox.memory.OxMemoryStoreImpl;

import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStreamReader;
import java.io.OutputStreamWriter;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.UUID;

/**
 * OxMemoryOntology — Markdown as the single source of truth for an agent's
 * long-term memory (Stage A / app 0.78).
 *
 * Every memory is a block in files/oxagents/&lt;id&gt;/memory.md:
 *   ⟦oxmem⟧{"id":...,"created":...,"type":...,"status":...,"people":...,"topics":...,"source":...,"supersedes":...,"hash":...}
 *   &lt;content lines&gt;
 *
 * SQLite (OxMemoryStore) is a derived, fully rebuildable index. Writes are
 * atomic: a single entry is appended + fsync'd; a rewrite (supersede / migrate)
 * uses a temp file + rename. See docs/memory-architecture-report.md §4.
 */
public final class OxMemoryOntology {

    public static final String SENTINEL = "⟦oxmem⟧";
    public static final String STATUS_ACTIVE = "active";
    public static final String STATUS_SUPERSEDED = "superseded";
    public static final String STATUS_ARCHIVED = "archived";

    private static void logError(Throwable t) {
        try {
            if (OxRuntime.appOrNull() != null) {
                logError(t);
            }
        } catch (Throwable ignored) { }
    }

    public static File memoryMd(String agentId) {
        File dir = new File(OxAgentStore.root(), agentId);
        if (!dir.exists()) dir.mkdirs();
        return new File(dir, "memory.md");
    }

    public static final class Entry {
        public String id = "";
        public long createdAt = 0;
        public String type = "note";     // fact | summary | turn | tool | note
        public String status = STATUS_ACTIVE;
        public String people = "";
        public String topics = "";
        public String source = "tool";
        public String supersedes = "";
        public String contentHash = "";
        public String content = "";
        /** Pinned read-always section: CORE / ABOUT_USER / ABOUT_AGENT / CURRENT.
         *  Empty for ordinary retrievable memory. */
        public String section = "";
        /** R01 / M5.1：是否已由 L2 晋级到 L3 常驻核心层。 */
        public boolean promoted = false;
        /** R01：编辑版本号（1 为初版，每次编辑递增并保留旧版于 history）。 */
        public int version = 1;
        /** R01：置信度 / 重要度（0..1）。 */
        public double confidence = 0.85;
        /** R01：关联的 L0 原始对话轮次/消息 ID（用于回源与原对话删除失效检测）。 */
        public String sourceTurnId = "";
        /** R01：原始 L0 对话已被用户删除时置 true（保留条目供核实，停止常驻自动注入）。 */
        public boolean sourceDeleted = false;
        /** R02 / M5.1：历史版本数组（OxNoteVersionStore.Version JSON）。 */
        public org.json.JSONArray history = new org.json.JSONArray();

        public JSONObject toMeta() {
            JSONObject o = new JSONObject();
            try {
                o.put("id", id);
                o.put("created", createdAt);
                o.put("type", type);
                o.put("status", status);
                o.put("people", people);
                o.put("topics", topics);
                o.put("source", source);
                o.put("supersedes", supersedes);
                o.put("section", section);
                o.put("hash", contentHash);
                o.put("promoted", promoted);
                o.put("version", Math.max(1, version));
                o.put("confidence", confidence);
                if (sourceTurnId != null && !sourceTurnId.isEmpty()) {
                    o.put("source_turn", sourceTurnId);
                }
                if (sourceDeleted) {
                    o.put("source_deleted", true);
                }
                if (history != null && history.length() > 0) {
                    o.put("history", history);
                }
            } catch (Throwable t) {
                logError(t);
            }
            return o;
        }
    }

    public static final class LegacyRow {
        public String kind;
        public String role;
        public String text;
        public long createdAt;
        public long invalidAt;
        public String source;
        public String hash;
    }

    public static String newPublicId() {
        return "mem_" + Long.toHexString(System.currentTimeMillis())
                + "_" + UUID.randomUUID().toString().substring(0, 8);
    }

    public static String contentHash(String content) {
        if (content == null) return "";
        try {
            MessageDigest md = MessageDigest.getInstance("SHA-256");
            byte[] d = md.digest(content.getBytes(StandardCharsets.UTF_8));
            StringBuilder sb = new StringBuilder();
            for (byte b : d) sb.append(String.format(Locale.US, "%02x", b & 0xff));
            return sb.toString();
        } catch (Throwable t) {
            return Integer.toHexString(content.hashCode());
        }
    }

    /** Append one entry to the markdown file (atomic enough: append + fsync). */
    public static synchronized void appendEntry(String agentId, Entry e) {
        appendEntryChecked(agentId, e);
    }

    /** D05：带 fsync 成功屏障的追加写入，仅在磁盘落盘成功后返回 true。 */
    public static synchronized boolean appendEntryChecked(String agentId, Entry e) {
        if (agentId == null || agentId.isEmpty()) return false;
        if (e == null || e.content == null || e.content.trim().isEmpty()) return false;
        if (e.id == null || e.id.isEmpty()) e.id = newPublicId();
        if (e.createdAt <= 0) e.createdAt = System.currentTimeMillis();
        if (e.contentHash == null || e.contentHash.isEmpty()) e.contentHash = contentHash(e.content);
        if (e.status == null || e.status.isEmpty()) e.status = STATUS_ACTIVE;
        if (e.version <= 0) e.version = 1;
        String block = SENTINEL + e.toMeta().toString() + "\n" + e.content.trim() + "\n";
        File f = memoryMd(agentId);
        File parent = f.getParentFile();
        if (parent != null && !parent.exists() && !parent.mkdirs() && !parent.isDirectory()) {
            return false;
        }
        try (FileOutputStream fos = new FileOutputStream(f, true);
             OutputStreamWriter w = new OutputStreamWriter(fos, StandardCharsets.UTF_8)) {
            w.write(block);
            w.flush();
            fos.getFD().sync();
            return true;
        } catch (Throwable t) {
            logError(t);
            return false;
        }
    }

    /** Replace the whole file with the given entries (temp + fsync + rename). */
    public static synchronized void rewriteAll(String agentId, List<Entry> entries) {
        rewriteAllChecked(agentId, entries);
    }

    /** D05：带 fsync 与原子替换成功屏障的重写，失败时原 memory.md 保持完好并返回 false。 */
    public static synchronized boolean rewriteAllChecked(String agentId, List<Entry> entries) {
        if (agentId == null || agentId.isEmpty() || entries == null) return false;
        StringBuilder sb = new StringBuilder();
        for (Entry e : entries) {
            if (e == null || e.content == null) continue;
            if (e.id == null || e.id.isEmpty()) e.id = newPublicId();
            if (e.contentHash == null || e.contentHash.isEmpty()) e.contentHash = contentHash(e.content);
            sb.append(SENTINEL).append(e.toMeta().toString())
                    .append("\n").append(e.content.trim()).append("\n");
        }
        File f = memoryMd(agentId);
        File dir = f.getParentFile();
        if (dir != null && !dir.exists() && !dir.mkdirs() && !dir.isDirectory()) return false;
        File tmp = new File(dir, f.getName() + ".tmp");
        try (FileOutputStream fos = new FileOutputStream(tmp);
             OutputStreamWriter w = new OutputStreamWriter(fos, StandardCharsets.UTF_8)) {
            w.write(sb.toString());
            w.flush();
            fos.getFD().sync();
        } catch (Throwable t) {
            logError(t);
            return false;
        }
        if (tmp.renameTo(f)) return true;
        if (f.exists() && !f.delete()) return false;
        return tmp.renameTo(f);
    }

    /** Mark an existing entry superseded and append a new version linking back. */
    public static synchronized String supersede(String agentId, String oldId, Entry next) {
        if (next == null || next.content == null || next.content.trim().isEmpty()) return "";
        List<Entry> all = parse(agentId);
        boolean found = false;
        for (Entry e : all) {
            if (e.id.equals(oldId) && STATUS_ACTIVE.equals(e.status)) {
                e.status = STATUS_SUPERSEDED;
                found = true;
                break;
            }
        }
        if (!found) return "";
        if (next.id == null || next.id.isEmpty()) next.id = newPublicId();
        next.supersedes = oldId;
        next.createdAt = System.currentTimeMillis();
        next.contentHash = contentHash(next.content);
        next.status = STATUS_ACTIVE;
        all.add(next);
        rewriteAll(agentId, all);
        return next.id;
    }

    public static synchronized List<Entry> parse(String agentId) {
        List<Entry> out = new ArrayList<>();
        String all = readAll(agentId);
        if (all.isEmpty()) return out;
        String[] lines = all.split("\n", -1);
        Entry cur = null;
        StringBuilder body = new StringBuilder();
        for (String line : lines) {
            if (line.startsWith(SENTINEL)) {
                if (cur != null) {
                    cur.content = body.toString().trim();
                    out.add(cur);
                }
                cur = new Entry();
                body.setLength(0);
                String json = line.substring(SENTINEL.length()).trim();
                try {
                    JSONObject o = new JSONObject(json);
                    cur.id = o.optString("id", "");
                    cur.createdAt = o.optLong("created", 0);
                    cur.type = o.optString("type", "note");
                    cur.status = o.optString("status", STATUS_ACTIVE);
                    cur.people = o.optString("people", "");
                    cur.topics = o.optString("topics", "");
                    cur.source = o.optString("source", "tool");
                    cur.supersedes = o.optString("supersedes", "");
                    cur.section = o.optString("section", "");
                    cur.contentHash = o.optString("hash", "");
                    cur.promoted = o.optBoolean("promoted", false);
                    cur.version = Math.max(1, o.optInt("version", 1));
                    cur.confidence = o.optDouble("confidence", 0.85);
                    cur.sourceTurnId = o.optString("source_turn", "");
                    cur.sourceDeleted = o.optBoolean("source_deleted", false);
                    org.json.JSONArray hist = o.optJSONArray("history");
                    cur.history = hist == null ? new org.json.JSONArray() : hist;
                } catch (Throwable t) {
                    cur = null;
                }
            } else if (cur != null) {
                body.append(line).append('\n');
            }
        }
        if (cur != null) {
            cur.content = body.toString().trim();
            out.add(cur);
        }
        return out;
    }

    /** Rebuild the SQLite derived index from the markdown source of truth. */
    public static void rebuildIndex(String agentId) {
        OxMemoryStoreImpl.get().upsertFromOntology(agentId, parse(agentId));
    }

    /** Migrate legacy SQLite rows + memory.txt into markdown (idempotent, eliminates memory.txt fork). */
    public static synchronized int migrateLegacy(String agentId) {
        File f = memoryMd(agentId);
        List<Entry> existing = (f.exists() && f.length() > 0) ? parse(agentId) : new ArrayList<>();
        java.util.Set<String> seenHashes = new java.util.HashSet<>();
        for (Entry e : existing) {
            if (e.contentHash != null && !e.contentHash.isEmpty()) seenHashes.add(e.contentHash);
            seenHashes.add(contentHash(e.content));
        }

        int added = 0;
        if (existing.isEmpty()) {
            for (LegacyRow r : OxMemoryStoreImpl.get().exportLegacyRows(agentId)) {
                String text = r.text == null ? "" : r.text.trim();
                if (text.isEmpty()) continue;
                String h = (r.hash == null || r.hash.isEmpty()) ? contentHash(text) : r.hash;
                if (!seenHashes.add(h)) continue;
                Entry e = new Entry();
                e.id = newPublicId();
                e.createdAt = r.createdAt > 0 ? r.createdAt : System.currentTimeMillis();
                e.type = r.kind == null ? "note" : r.kind;
                e.status = r.invalidAt > 0 ? STATUS_SUPERSEDED : STATUS_ACTIVE;
                e.source = r.source == null || r.source.isEmpty() ? "migrated" : r.source;
                e.content = text;
                e.contentHash = h;
                existing.add(e);
                added++;
            }
        }

        // D04：无损归并孤立的 memory.txt 并归档重命名，彻底消除双份写入/注入分叉
        File legacyTxt = new File(new File(OxAgentStore.root(), agentId), "memory.txt");
        if (legacyTxt.isFile() && legacyTxt.length() > 0) {
            String memTxt = readFile(legacyTxt);
            for (String rawLine : memTxt.split("\n")) {
                String line = rawLine.trim();
                if (line.isEmpty()) continue;
                // 剥离旧 appendMemory 前缀 "yyyy-MM-dd HH:mm  "
                String body = line.replaceFirst("^\\d{4}-\\d{2}-\\d{2}\\s+\\d{2}:\\d{2}\\s{1,2}", "").trim();
                if (body.isEmpty()) body = line;
                String h = contentHash(body);
                if (!seenHashes.add(h) || !seenHashes.add(contentHash("用户：" + body))) continue;
                Entry e = new Entry();
                e.id = newPublicId();
                e.createdAt = System.currentTimeMillis();
                e.type = "fact";
                e.section = "ABOUT_USER";
                e.source = "migrated:memory.txt";
                e.content = body;
                e.contentHash = h;
                existing.add(e);
                added++;
            }
            if (added == 0 || rewriteAllChecked(agentId, existing)) {
                File bak = new File(legacyTxt.getParentFile(), "memory.txt.migrated");
                if (bak.exists()) bak.delete();
                legacyTxt.renameTo(bak);
                return added;
            }
        }

        if (added > 0) rewriteAllChecked(agentId, existing);
        return added;
    }

    /** D04 / R01：将 memory.md 中所有有效 L3 常驻条目同步写回 core.md 的 PROMOTED_L3 节（带 fsync）。 */
    public static synchronized boolean syncCorePromoted(String agentId, List<Entry> entries) {
        ensureCore(agentId);
        StringBuilder sb = new StringBuilder();
        if (entries != null) {
            for (Entry e : entries) {
                if (e == null || !STATUS_ACTIVE.equals(e.status) || !e.promoted || e.sourceDeleted) continue;
                String line = e.content == null ? "" : e.content.trim();
                if (line.isEmpty()) continue;
                sb.append("- [").append(e.id).append("] ").append(line).append('\n');
            }
        }
        if (sb.length() == 0) {
            sb.append("（暂无常驻核心记忆；可在记忆页将重要 L2 记忆晋级为常驻）\n");
        }
        writeSection(agentId, "PROMOTED_L3", sb.toString().trim());
        return coreFile(agentId).exists();
    }

    private static String readAll(String agentId) {
        File f = memoryMd(agentId);
        if (!f.exists()) return "";
        try (BufferedReader r = new BufferedReader(new InputStreamReader(
                new FileInputStream(f), StandardCharsets.UTF_8))) {
            StringBuilder sb = new StringBuilder();
            String line;
            while ((line = r.readLine()) != null) sb.append(line).append('\n');
            return sb.toString();
        } catch (Throwable t) {
            logError(t);
            return "";
        }
    }

    // ---------------- CORE / ABOUT_USER / ABOUT_AGENT / CURRENT ----------------

    /** Pinned read-always layers live in a separate, human-editable file so the
     *  retrievable memory.md stays free of non-recall content. */
    public static File coreFile(String agentId) {
        File dir = new File(OxAgentStore.root(), agentId);
        if (!dir.exists()) dir.mkdirs();
        return new File(dir, "core.md");
    }

    /** Seed the pinned layers once. ABOUT_USER is pre-filled from the legacy
     *  memory.txt so existing stable user facts survive the migration. */
    public static synchronized void ensureCore(String agentId) {
        File f = coreFile(agentId);
        if (f.exists() && f.length() > 0) return;
        String mem = OxAgentStore.loadMemory(agentId, Integer.MAX_VALUE);
        StringBuilder sb = new StringBuilder();
        sb.append("## CORE\n")
          .append("你是 OrionekoX 本地记忆助手。记忆库以 Markdown 为唯一事实来源，")
          .append("可在 files/oxagents/<id>/memory.md 审阅与编辑。\n")
          .append("稳定记忆每会话固定注入；同一主题有冲突时以时间最新的事实为准。\n\n");
        sb.append("## ABOUT_USER\n");
        if (mem != null && !mem.trim().isEmpty()) {
            sb.append(mem.trim()).append("\n");
        } else {
            sb.append("（暂无用户长期记忆；用户提到的稳定偏好会被自动记录）\n");
        }
        sb.append("\n## ABOUT_AGENT\n");
        sb.append("本助手由 AI 驱动，负责本地记忆的写入、检索与压缩；所有记忆仅存于本机。\n\n");
        sb.append("## CURRENT\n");
        sb.append("（当前任务状态；由会话动态更新）\n");
        writeFile(f, sb.toString());
    }

    public static String readSection(String agentId, String section) {
        File f = coreFile(agentId);
        if (!f.exists()) return "";
        String all = readFile(f);
        String marker = "## " + section;
        int i = all.indexOf(marker);
        if (i < 0) return "";
        int start = i + marker.length();
        int end = all.indexOf("\n## ", start);
        String body = end < 0 ? all.substring(start) : all.substring(start, end);
        return body.trim();
    }

    public static synchronized void writeSection(String agentId, String section, String content) {
        File f = coreFile(agentId);
        ensureCore(agentId);
        String all = readFile(f);
        String marker = "## " + section;
        int i = all.indexOf(marker);
        String body = (content == null ? "" : content.trim()) + "\n";
        if (i < 0) {
            all = all + "\n" + marker + "\n" + body;
        } else {
            int start = i + marker.length();
            int end = all.indexOf("\n## ", start);
            if (end < 0) {
                all = all.substring(0, start) + "\n" + body;
            } else {
                all = all.substring(0, start) + "\n" + body + all.substring(end);
            }
        }
        writeFile(f, all);
    }

    /** Update an existing entry's content in place so the Markdown source of
     *  truth stays consistent with the derived SQLite index after a richer
     *  fact replacement (consolidateFact). */
    public static synchronized boolean updateEntry(String agentId, String publicId,
            String content, String contentHash, long createdAt) {
        List<Entry> all = parse(agentId);
        for (Entry e : all) {
            if (e.id.equals(publicId)) {
                e.content = content;
                e.contentHash = contentHash;
                e.createdAt = createdAt;
                e.status = STATUS_ACTIVE;
                rewriteAll(agentId, all);
                return true;
            }
        }
        return false;
    }

    /** Mark an entry superseded without appending a replacement (the replacement
     *  is created by the caller's normal insert path, carrying supersedes). */
    public static synchronized boolean markSuperseded(String agentId, String oldId) {
        List<Entry> all = parse(agentId);
        boolean found = false;
        for (Entry e : all) {
            if (e.id.equals(oldId) && STATUS_ACTIVE.equals(e.status)) {
                e.status = STATUS_SUPERSEDED;
                found = true;
                break;
            }
        }
        if (found) rewriteAll(agentId, all);
        return found;
    }

    private static String readFile(File f) {
        if (!f.exists()) return "";
        try (BufferedReader r = new BufferedReader(new InputStreamReader(
                new FileInputStream(f), StandardCharsets.UTF_8))) {
            StringBuilder sb = new StringBuilder();
            String line;
            while ((line = r.readLine()) != null) sb.append(line).append('\n');
            return sb.toString();
        } catch (Throwable t) {
            logError(t);
            return "";
        }
    }

    private static void writeFile(File f, String text) {
        File dir = f.getParentFile();
        if (dir != null && !dir.exists()) dir.mkdirs();
        File tmp = new File(dir, f.getName() + ".tmp");
        try (FileOutputStream fos = new FileOutputStream(tmp);
             OutputStreamWriter w = new OutputStreamWriter(fos, StandardCharsets.UTF_8)) {
            w.write(text);
            w.flush();
            fos.getFD().sync();
        } catch (Throwable t) {
            logError(t);
            return;
        }
        if (!tmp.renameTo(f)) {
            f.delete();
            tmp.renameTo(f);
        }
    }
}
