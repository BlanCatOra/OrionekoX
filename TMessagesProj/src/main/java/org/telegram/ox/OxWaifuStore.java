package org.telegram.ox;

import android.util.AtomicFile;
import java.io.*;
import java.nio.ByteBuffer;
import java.nio.charset.*;
import java.security.MessageDigest;

/** The actual per-Agent workspace file, with bounded reads and compare-before-save. */
public final class OxWaifuStore {
    public static final String NAME="waifu.md";
    public static final class Snapshot {
        public final boolean exists;
        public final String raw,revision;
        private Snapshot(boolean exists,String raw){this.exists=exists;this.raw=raw;revision=exists?digest(raw):"missing";}
        public String editorText(){return exists?raw:OxWaifuConfig.template();}
        public OxWaifuConfig rules(){return exists?OxWaifuConfig.parse(raw):OxWaifuConfig.legacy();}
    }
    private OxWaifuStore(){}
    public static File workspace(String id)throws IOException{
        if(id==null||id.isEmpty()||id.equals(".")||id.equals("..")||id.contains("/")||id.contains("\\"))throw new IOException("无效的Agent标识");
        File root=new File(OxRuntime.app().getFilesDir(),"oxworkspace").getCanonicalFile();
        File raw=new File(root,id).getAbsoluteFile(),dir=raw.getCanonicalFile();
        if(!root.equals(dir.getParentFile())||!raw.equals(dir))throw new IOException("Agent工作区路径无效");return dir;
    }
    public static File file(String id)throws IOException{
        File base=workspace(id),file=new File(base,NAME);
        for(String suffix:new String[]{"",".new",".bak"}){
            File path=new File(file.getPath()+suffix).getAbsoluteFile();
            if(isLink(path)||!path.equals(path.getCanonicalFile()))throw new IOException("waifu.md 不接受符号链接");
        }
        return file;
    }
    public static synchronized Snapshot read(String id)throws IOException{return readFile(file(id));}
    public static OxWaifuConfig rules(String id)throws IOException{
        try{return read(id).rules();}catch(IllegalArgumentException error){throw new IOException(error.getMessage(),error);}
    }
    public static synchronized Snapshot save(String id,String raw,String expectedRevision)throws IOException{
        try{OxWaifuConfig.parse(raw);}catch(IllegalArgumentException error){throw new IOException(error.getMessage(),error);}
        File file=file(id);Snapshot current=readFile(file);
        if(current.exists&&current.raw.equals(raw))return current; // A lost save ACK can be confirmed again.
        if(!current.revision.equals(expectedRevision))throw new IOException("文件已在其他地方更改，当前草稿已保留；请重新载入后合并。");
        File parent=file.getParentFile();if(!parent.isDirectory()&&!parent.mkdirs())throw new IOException("无法创建Agent工作区");
        AtomicFile atomic=new AtomicFile(file);FileOutputStream output=null;
        try{
            output=atomic.startWrite();output.write(raw.getBytes(StandardCharsets.UTF_8));output.getFD().sync();atomic.finishWrite(output);output=null;
            Snapshot saved=readFile(file);if(!saved.exists||!raw.equals(saved.raw))throw new IOException("保存结果未能确认，编辑内容已保留");return saved;
        }catch(IOException error){if(output!=null)atomic.failWrite(output);throw error;}
    }
    public static synchronized void remove(String id,String expectedRevision)throws IOException{
        File file=file(id);Snapshot current=readFile(file);if(!current.exists)return;
        if(!current.revision.equals(expectedRevision))throw new IOException("文件已更改，请重新载入后再恢复全局设置。");
        new AtomicFile(file).delete();if(file.exists()||new File(file+".bak").exists()||new File(file+".new").exists())throw new IOException("未能移除本地规则，仍保留原状态。");
    }
    /** Keep unreadable bytes intact while returning to the global policy. */
    public static synchronized String quarantineInvalid(String id)throws IOException{
        File file=new File(workspace(id),NAME);boolean invalid=false;
        try{Snapshot snapshot=readFile(file(id));if(!snapshot.exists)return null;snapshot.rules();}
        catch(IOException|IllegalArgumentException failure){invalid=true;}
        if(!invalid)throw new IOException("文件目前有效，请重新载入后确认，未移动任何文件。");
        String name=NAME+".invalid-"+System.currentTimeMillis()+"-"+java.util.UUID.randomUUID().toString().substring(0,6);
        for(String suffix:new String[]{"",".bak",".new"}){
            File source=new File(file.getPath()+suffix);if(!existsNoFollow(source))continue;
            File preserved=new File(file.getParentFile(),name+suffix);
            if(preserved.exists()||!source.renameTo(preserved))throw new IOException("未能保留错误文件，原始内容没有删除。");
        }
        if(readFile(file).exists)throw new IOException("规则文件仍存在，请重新载入检查。");return name;
    }
    private static boolean existsNoFollow(File file)throws IOException{
        try{android.system.Os.lstat(file.getPath());return true;}
        catch(android.system.ErrnoException error){if(error.errno==android.system.OsConstants.ENOENT)return false;throw new IOException("无法检查规则文件",error);}
    }
    private static boolean isLink(File file)throws IOException{
        try{return android.system.OsConstants.S_ISLNK(android.system.Os.lstat(file.getPath()).st_mode);}
        catch(android.system.ErrnoException error){if(error.errno==android.system.OsConstants.ENOENT)return false;throw new IOException("无法检查规则文件",error);}
    }
    private static Snapshot readFile(File file)throws IOException{
        AtomicFile atomic=new AtomicFile(file);
        try(InputStream input=atomic.openRead();ByteArrayOutputStream bytes=new ByteArrayOutputStream()){
            byte[] buffer=new byte[2048];int n,total=0;
            while((n=input.read(buffer))!=-1){total+=n;if(total>OxWaifuConfig.MAX_BYTES)throw new IOException("waifu.md 不能超过32KB");bytes.write(buffer,0,n);}
            try{return new Snapshot(true,StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(bytes.toByteArray())).toString());}
            catch(CharacterCodingException malformed){throw new IOException("waifu.md 不是有效的UTF-8文本，请修正原文件。",malformed);}
        }catch(FileNotFoundException missing){if(file.exists()||new File(file+".bak").exists())throw missing;return new Snapshot(false,"");}
    }
    private static String digest(String raw){
        try{byte[] bytes=MessageDigest.getInstance("SHA-256").digest(raw.getBytes(StandardCharsets.UTF_8));StringBuilder hex=new StringBuilder(64);for(byte b:bytes){hex.append(Character.forDigit((b>>>4)&15,16)).append(Character.forDigit(b&15,16));}return hex.toString();}
        catch(Exception impossible){throw new IllegalStateException(impossible);}
    }
}
