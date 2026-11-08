package org.telegram.ox;

import android.util.AtomicFile;
import org.json.*;
import java.io.*;
import java.nio.charset.StandardCharsets;

/** Atomic metadata isolated by canonical conversation owner and connection fingerprint. */
public final class OxHarnessSessions {
    private static File file(String owner,String binding)throws IOException{
        File rawRoot=new File(OxRuntime.app().getFilesDir().getCanonicalFile(),"oxharness").getAbsoluteFile();
        File root=rawRoot.getCanonicalFile();if(!root.equals(rawRoot)||!binding.matches("[a-f0-9]{64}"))throw new IOException("Harness连接记录根路径无效");
        File dir=new File(root,OxHarnessConversation.hash(owner));if(!dir.getCanonicalFile().getParentFile().equals(root))throw new IOException("Harness归属路径无效");
        File f=new File(dir,binding+".json");for(String suffix:new String[]{"",".bak",".new"})if(!new File(f+suffix).getAbsoluteFile().equals(new File(f+suffix).getCanonicalFile()))throw new IOException("Harness连接记录不接受符号链接");return f;
    }
    public static synchronized OxHarnessConversation read(String owner,OxAgent agent)throws Exception{
        String binding=OxHarnessConversation.binding(agent);File f=file(owner,binding);AtomicFile a=new AtomicFile(f);
        try(InputStream in=a.openRead();ByteArrayOutputStream b=new ByteArrayOutputStream()){
            byte[] data=new byte[4096];int n;while((n=in.read(data))!=-1){if(b.size()+n>4*1024*1024)throw new IOException("Harness连接记录过大，未继续发送");b.write(data,0,n);}
            return OxHarnessConversation.fromJson(new JSONObject(new String(b.toByteArray(),StandardCharsets.UTF_8)),owner,binding);
        }catch(FileNotFoundException e){if(f.exists()||new File(f+".bak").exists())throw e;return new OxHarnessConversation(owner,binding);}
    }
    private static void save(OxHarnessConversation c)throws Exception{
        File f=file(c.owner,c.binding);if(!f.getParentFile().isDirectory()&&!f.getParentFile().mkdirs())throw new IOException("无法创建Harness连接目录");AtomicFile a=new AtomicFile(f);FileOutputStream out=null;byte[] bytes=c.toJson().toString().getBytes(StandardCharsets.UTF_8);
        if(bytes.length>4*1024*1024)throw new IOException("Harness连接记录过大，未继续发送");
        try{out=a.startWrite();out.write(bytes);out.getFD().sync();a.finishWrite(out);out=null;
            try(InputStream in=a.openRead();ByteArrayOutputStream verified=new ByteArrayOutputStream()){
                byte[] buf=new byte[4096];int n;while((n=in.read(buf))!=-1){if(verified.size()+n>4*1024*1024)throw new IOException("Harness记录校验超出大小限制");verified.write(buf,0,n);}
                if(!java.util.Arrays.equals(bytes,verified.toByteArray()))throw new IOException("Harness连接记录保存校验失败");
            }
        }catch(Exception e){if(out!=null)a.failWrite(out);throw e;}
    }
    public static final class Prepared {public final String prompt,bridge,attempt;public final JSONArray inputRows;Prepared(String p,String b,String a,JSONArray rows){prompt=p;bridge=b;attempt=a;inputRows=rows;}}
    public static synchronized Prepared prepare(String owner,OxAgent agent,JSONArray transcript,String user,String system)throws Exception{
        OxHarnessConversation c=read(owner,agent);String prompt=c.prepare(transcript,user,system);save(c);return new Prepared(prompt,c.bridge,c.pending.getString("attempt"),new JSONArray(c.inputRows.toString()));
    }
    public static synchronized void bind(String owner,OxAgent agent,String user,String attempt,String bridge,String nativeId)throws Exception{
        if(!bridge.matches("[A-Za-z0-9_-]{1,200}"))throw new IOException("桥接返回的会话标识无效");OxHarnessConversation c=read(owner,agent);
        if(c.pending==null||!user.equals(c.pending.getString("user"))||!attempt.equals(c.pending.getString("attempt")))throw new IOException("Harness任务归属已改变");c.bridge=bridge;c.nativeSession=nativeId==null?"":nativeId;save(c);
    }
    /** Receipt hash distinguishes a native final from an answer produced by another backend. */
    public static synchronized void generated(String owner,OxAgent agent,String user,String attempt,String bridge,String text)throws Exception{
        OxHarnessConversation c=read(owner,agent);
        if(!bridge.equals(c.bridge)||c.pending==null||!user.equals(c.pending.getString("user"))||!attempt.equals(c.pending.getString("attempt")))throw new IOException("Harness结果对应的任务已改变");
        c.pending.put("generated",OxHarnessConversation.hash("assistant\0"+(text==null?"":text)));save(c);
    }
    public static synchronized void expired(String owner,OxAgent agent,String expected)throws Exception{
        OxHarnessConversation c=read(owner,agent);if(!expected.equals(c.bridge))return;
        c.previous.put(new JSONObject().put("bridge",c.bridge).put("native",c.nativeSession).put("at",System.currentTimeMillis()));c.bridge="";c.nativeSession="";save(c);
    }
    public static synchronized void nativeId(String owner,OxAgent agent,String bridge,String nativeId)throws Exception{
        if(nativeId==null||nativeId.isEmpty())return;OxHarnessConversation c=read(owner,agent);if(!bridge.equals(c.bridge)||nativeId.equals(c.nativeSession))return;c.nativeSession=nativeId;save(c);
    }
}
