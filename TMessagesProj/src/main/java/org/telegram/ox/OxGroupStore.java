package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;

import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;

/**
 * Local group membership and strict conversation journal. Legacy preference logs
 * are imported on the first successful journal update, without discarding the original.
 */
public class OxGroupStore {

    private static SharedPreferences prefs() {
        return OxRuntime.app().getSharedPreferences("ox_groups", Context.MODE_PRIVATE);
    }

    /** Positive chat/channel id; accepts the negative dialog id too. */
    private static long key(long id) {
        if (id < 0) {
            if (id <= -1000000000000L) return -id - 1000000000000L;
            return -id;
        }
        return id;
    }

    public static long canonicalId(long id){return key(id);}

    public static synchronized List<String> agentIds(long chatId) {
        String raw = prefs().getString("chat_" + key(chatId), "");
        ArrayList<String> out = new ArrayList<>();
        if (raw == null || raw.trim().isEmpty()) return out;
        for (String part : raw.split(",")) {
            if (!part.trim().isEmpty() && !out.contains(part.trim())) out.add(part.trim());
        }
        return out;
    }

    public static synchronized List<OxAgent> agents(long chatId) {
        ArrayList<OxAgent> out = new ArrayList<>();
        for (String id : agentIds(chatId)) {
            OxAgent a = OxAgentStore.loadAgent(id);
            if (a != null) out.add(a);
        }
        return out;
    }

    public static synchronized boolean hasAgents(long chatId) {
        return !agentIds(chatId).isEmpty();
    }

    public static synchronized void addAgent(long chatId, String agentId) {
        if (agentId == null || agentId.isEmpty()) return;
        LinkedHashSet<String> ids = new LinkedHashSet<>(agentIds(chatId));
        ids.add(agentId);
        prefs().edit().putString("chat_" + key(chatId), join(ids)).apply();
    }

    public static synchronized void removeAgent(long chatId, String agentId) {
        LinkedHashSet<String> ids = new LinkedHashSet<>(agentIds(chatId));
        ids.remove(agentId);
        prefs().edit().putString("chat_" + key(chatId), join(ids)).apply();
    }

    public static synchronized List<Long> chatIds() {
        ArrayList<Long> out = new ArrayList<>();
        try {
            for (String key : prefs().getAll().keySet()) {
                if (key == null || !key.startsWith("chat_")) continue;
                try {
                    out.add(Long.parseLong(key.substring(5)));
                } catch (Throwable t) {
                org.telegram.ox.OxLog.w("OxGroupStore", "操作失败", t);
                }
            }
        } catch (Throwable t) {
        org.telegram.ox.OxLog.w("OxGroupStore", "操作失败", t);
        }
        return out;
    }

    /** 群名。不存在返回空串（不是 null，调用方少一层判空）。 */
    @NonNull
    public static synchronized String groupName(long chatId) {
        try {
            String s = prefs().getString("name_" + key(chatId), "");
            return s == null ? "" : s;
        } catch (Throwable t) {
            return "";
        }
    }

    /** 存群名。P6 前群名在 Telegram 的 chat.title 里，现在自己存。 */
    public static synchronized void setGroupName(long chatId, @Nullable String name) {
        // commit 不用 apply：建群后立刻 build() 会读 chatIds()，
        // apply 是异步落盘，读到的可能还是旧快照（实测建群后 prefs
        // 文件根本没生成）。
        prefs().edit().putString("name_" + key(chatId),
                name == null ? "" : name).commit();
    }

    public static synchronized boolean isLocalGroup(long chatId) {
        return prefs().contains("chat_" + key(chatId));
    }

    /** Marks a chat as created inside OrionekoX. Real Telegram groups that merely
     *  contain an Ox agent must not be treated as locally-created targets. */
    public static synchronized void markLocallyCreated(long chatId) {
        SharedPreferences.Editor editor=prefs().edit().putBoolean("created_" + key(chatId), true);
        if(!prefs().contains("chat_"+key(chatId)))editor.putString("chat_"+key(chatId),"");
        editor.apply();
    }

    public static synchronized boolean isLocallyCreated(long chatId) {
        return prefs().getBoolean("created_" + key(chatId), false);
    }

    private static java.io.File groupDirectory(long chatId)throws java.io.IOException{
        long id=key(chatId);if(id<=0)throw new java.io.IOException("invalid group identity");
        java.io.File base=new java.io.File(OxRuntime.app().getFilesDir().getCanonicalFile(),"oxgroups");
        java.io.File dir=new java.io.File(base,Long.toString(id));
        if(!base.equals(base.getCanonicalFile())||!dir.equals(dir.getCanonicalFile()))throw new java.io.IOException("group directory cannot be a symlink");
        return dir;
    }
    private static java.io.File chatFile(long chatId)throws java.io.IOException{return new java.io.File(groupDirectory(chatId),"chat.json");}
    /** Originals shared with this group stay outside every Agent's editable workspace. */
    public static java.io.File attachmentsDirectory(long chatId)throws java.io.IOException{
        java.io.File dir=new java.io.File(groupDirectory(chatId),"attachments");
        if(!dir.equals(dir.getCanonicalFile()))throw new java.io.IOException("group attachment directory cannot be a symlink");return dir;
    }
    private static boolean exists(java.io.File file){return file.exists()||new java.io.File(file.getPath()+".bak").exists();}
    public static synchronized List<OxChatEntry> loadChatChecked(long chatId)throws Exception{
        java.io.File file=chatFile(chatId);
        if(exists(file))return OxChatJournal.read(file);
        String legacy=prefs().getString("log_"+key(chatId),"");
        return legacy==null||legacy.isEmpty()?new ArrayList<>():OxChatEntry.fromJsonArray(new JSONArray(legacy));
    }
    public static synchronized boolean mutateChatChecked(long chatId,OxAgentStore.ChatMutation mutation){
        try{
            java.io.File file=chatFile(chatId);final List<OxChatEntry> legacy=exists(file)?null:loadChatChecked(chatId);
            return OxChatJournal.update(file,entries->{if(legacy!=null)entries.addAll(legacy);mutation.apply(entries);});
        }catch(Exception failure){OxRuntime.e("OxGroupStore.mutateChatChecked",failure);return false;}
    }
    /** Complete history. Display/context windows are views, not destructive storage caps. */
    public static synchronized List<OxChatEntry> loadChat(long chatId){
        try{return loadChatChecked(chatId);}catch(Exception failure){OxRuntime.e("OxGroupStore.loadChat",failure);return new ArrayList<>();}
    }

    public static synchronized void appendChat(long chatId, String role, String content) {
        appendChat(chatId, role, content, null);
    }

    public static synchronized void appendChat(long chatId, String role, String content, String imagePath) {
        appendChat(chatId, role, content, imagePath, null);
    }

    public static synchronized void appendChat(long chatId, String role, String content,
            String imagePath, String sender) {
        appendEntry(chatId, new OxChatEntry(role, content, System.currentTimeMillis(), imagePath), sender);
    }

    public static synchronized boolean removeEntry(long chatId,long ts,String role){
        return mutateChatChecked(chatId,entries->{for(OxChatEntry entry:entries)if(entry.ts==ts&&(role==null||role.equals(entry.role))){entries.remove(entry);break;}});
    }
    public static synchronized boolean updateEntry(long chatId,long ts,String role,String content){
        if(content==null||content.trim().isEmpty())return false;
        return mutateChatChecked(chatId,entries->{for(OxChatEntry entry:entries)if(entry.ts==ts&&(role==null||role.equals(entry.role))){entry.content=content;entry.edited=true;break;}});
    }
    public static synchronized boolean updateReaction(long chatId,long ts,String role,String reaction){
        return mutateChatChecked(chatId,entries->{for(OxChatEntry entry:entries)if(entry.ts==ts&&(role==null||role.equals(entry.role))){entry.reaction=reaction==null||reaction.isEmpty()?null:reaction;break;}});
    }
    public static synchronized void appendEntry(long chatId,OxChatEntry entry,String sender){
        if(entry==null||entry.content==null||entry.content.trim().isEmpty())return;
        if(sender!=null)entry.sender=sender;
        if(entry.id==null)entry.id=java.util.UUID.randomUUID().toString();
        mutateChatChecked(chatId,entries->{for(OxChatEntry old:entries)if(entry.id.equals(old.id))return;entries.add(entry);});
    }

    /** Most recent image sent in this group, used when a later turn refers to it. */
    public static synchronized String lastImage(long chatId) {
        List<OxChatEntry> chat = loadChat(chatId);
        for (int i = chat.size() - 1; i >= 0; i--) {
            OxChatEntry e = chat.get(i);
            if (e.imagePath != null && !e.imagePath.isEmpty() && new java.io.File(e.imagePath).isFile()) {
                return e.imagePath;
            }
        }
        return null;
    }

    public static synchronized void clearChat(long chatId) {
        try{new android.util.AtomicFile(chatFile(chatId)).delete();}catch(Exception failure){OxRuntime.e("OxGroupStore.clearChat",failure);return;}
        prefs().edit().remove("chat_"+key(chatId)).remove("log_"+key(chatId)).remove("name_"+key(chatId)).remove("created_"+key(chatId)).apply();
    }

    private static String join(Iterable<String> ids) {
        StringBuilder sb = new StringBuilder();
        for (String id : ids) {
            if (sb.length() > 0) sb.append(',');
            sb.append(id);
        }
        return sb.toString();
    }
}
