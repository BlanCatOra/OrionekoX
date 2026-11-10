package org.telegram.ox.ui.chat;

import android.content.ContentResolver;
import androidx.annotation.NonNull;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import java.util.*;

/** A short-lived read grant shared by concurrent imports, transferred intact on recreation. */
final class OxAttachmentGrant {
    static final class Lease {
        final Uri uri; final String id;
        Lease(Uri uri,String id){this.uri=uri;this.id=id;}
    }
    private static final class State { boolean acquired; final Set<String> holders=new HashSet<>(); }

    /**
     * 引用计数的纯逻辑（D04.3）。
     *
     * <p>抽出来是为了能单测：{@code acquire/release} 依赖 ContentResolver
     * 和 Uri，纯 JVM 跑不了，但「什么时候该真正释放」是纯集合运算——
     * 多个 import 共享同一 URI 的 grant，最后一个释放才真正释放。
     *
     * <p>返回 true 表示这是最后一个持有者，调用方该去
     * {@code releasePersistableUriPermission}。
     */
    static boolean lastHolder(@NonNull Set<String> holders, @NonNull String id) {
        holders.remove(id);
        return holders.isEmpty();
    }
    private static final Map<Uri,State> live=new HashMap<>();
    private OxAttachmentGrant() { }

    static synchronized Lease acquire(ContentResolver resolver,Uri uri,boolean persistable){
        State state=live.get(uri);
        if(state==null){state=new State();live.put(uri,state);}
        if(persistable && !state.acquired && !hasRead(resolver,uri)){
            try{resolver.takePersistableUriPermission(uri,Intent.FLAG_GRANT_READ_URI_PERMISSION);state.acquired=true;}
            catch(SecurityException ignored){ /* The picker result still carries its temporary grant. */ }
        }
        Lease lease=new Lease(uri,UUID.randomUUID().toString());state.holders.add(lease.id);return lease;
    }
    static boolean hasRead(ContentResolver resolver,Uri uri){
        for(android.content.UriPermission permission:resolver.getPersistedUriPermissions())
            if(permission.getUri().equals(uri)&&permission.isReadPermission())return true;
        return false;
    }
    static synchronized void save(Lease lease,Bundle state){
        if(lease==null)return;State item=live.get(lease.uri);if(item==null)return;
        state.putString("ox.attach.grant.uri",lease.uri.toString());state.putString("ox.attach.grant.id",lease.id);
        state.putBoolean("ox.attach.grant.owned",item.acquired);
    }
    static synchronized Lease restore(Bundle state){
        String uri=state.getString("ox.attach.grant.uri"),id=state.getString("ox.attach.grant.id");
        if(uri==null||id==null)return null;
        Lease lease=new Lease(Uri.parse(uri),id);State item=live.get(lease.uri);
        if(item==null){item=new State();live.put(lease.uri,item);}
        item.acquired|=state.getBoolean("ox.attach.grant.owned");item.holders.add(id);return lease;
    }
    static synchronized void release(ContentResolver resolver,Lease lease){
        if(lease==null)return;State state=live.get(lease.uri);if(state==null)return;
        if(!state.holders.contains(lease.id))return;
        if(!lastHolder(state.holders,lease.id))return;
        live.remove(lease.uri);
        if(state.acquired)try{resolver.releasePersistableUriPermission(lease.uri,Intent.FLAG_GRANT_READ_URI_PERMISSION);}
        catch(SecurityException ignored){ /* Already revoked by the provider or system. */ }
    }
}
