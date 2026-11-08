package org.telegram.ox.ui.chat;

import org.json.JSONObject;
import org.telegram.ox.OxChatEntry;
import java.security.MessageDigest;
import java.util.UUID;

/** One unacknowledged composer intent, independent of callback delivery or page reconstruction. */
public final class OxDraftIdentity {
    private String id,fingerprint;

    public String prepare(String text,OxChatEntry quote){
        String next=fingerprint(text,quote);
        if(id==null||!next.equals(fingerprint)){id=UUID.randomUUID().toString();fingerprint=next;}
        return id;
    }
    public void accepted(String confirmedId){if(id!=null&&id.equals(confirmedId))clear();}
    public void clear(){id=null;fingerprint=null;}
    public String pendingId(){return id;}
    /** The body is already in saved UI state; avoid storing another copy of it. */
    public String save(){
        if(id==null)return null;
        try{return new JSONObject().put("v",1).put("id",id).put("fingerprint",fingerprint).toString();}
        catch(Exception impossible){throw new IllegalStateException(impossible);}
    }
    public void restore(String serialized){
        clear();if(serialized==null)return;
        try{
            JSONObject state=new JSONObject(serialized);if(state.getInt("v")!=1)return;
            String candidate=state.getString("id"),digest=state.getString("fingerprint");
            if(!UUID.fromString(candidate).toString().equals(candidate)||!digest.matches("[0-9a-f]{64}"))return;
            id=candidate;fingerprint=digest;
        }catch(Exception malformed){clear();}
    }
    private static String fingerprint(String text,OxChatEntry quote){
        try{
            MessageDigest digest=MessageDigest.getInstance("SHA-256");
            field(digest,text);
            field(digest,quote==null?null:quote.id==null?OxChatEntry.deriveId(quote.role,quote.ts,quote.content):quote.id);
            field(digest,quote==null?null:quote.role);
            field(digest,quote==null?null:quote.content);
            byte[] bytes=digest.digest();StringBuilder hex=new StringBuilder(64);
            for(byte value:bytes){hex.append(Character.forDigit((value>>>4)&15,16));hex.append(Character.forDigit(value&15,16));}
            return hex.toString();
        }catch(Exception failure){throw new IllegalStateException("Draft identity unavailable",failure);}
    }
    /** Length-prefixed UTF-16 also distinguishes malformed surrogate input without large copies. */
    private static void field(MessageDigest digest,String value){
        int size=value==null?-1:value.length();
        digest.update((byte)(size>>>24));digest.update((byte)(size>>>16));digest.update((byte)(size>>>8));digest.update((byte)size);
        if(value==null)return;
        byte[] buffer=new byte[2048];int used=0;
        for(int i=0;i<value.length();i++){
            char ch=value.charAt(i);buffer[used++]=(byte)(ch>>>8);buffer[used++]=(byte)ch;
            if(used==buffer.length){digest.update(buffer);used=0;}
        }
        if(used>0)digest.update(buffer,0,used);
    }
}
