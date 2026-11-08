package org.telegram.ox.ui.chat;

import org.json.JSONObject;
import org.telegram.ox.OxChatEntry;
import org.telegram.ox.OxHarnessConversation;
import java.io.*;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.util.Locale;

/** A stable input manifest; network code may consume only its verified private staging copy. */
public final class OxHarnessAttachment {
    public final String messageId,name,mime,kind,sha256,source,id;
    public final long bytes;
    private final File root,file;

    private OxHarnessAttachment(File root,File file,OxChatEntry entry,String owner,String name,
            String mime,String kind,String digest,long bytes){
        this.root=root;this.file=file;messageId=OxConversation.id(entry);this.name=name;this.mime=mime;
        this.kind=kind;sha256=digest;this.bytes=bytes;
        source=OxHarnessConversation.hash(owner+"\0"+messageId);
        id=OxHarnessConversation.hash(digest+"\0"+mime+"\0"+kind+"\0"+name+"\0"+source);
    }

    public static OxHarnessAttachment describe(File ownedRoot,String owner,OxChatEntry entry)throws IOException{
        boolean image=entry.imagePath!=null&&!entry.imagePath.isEmpty(),document=entry.filePath!=null&&!entry.filePath.isEmpty();
        if(!image&&!document)return null;
        if(image&&document)throw new IOException("同一条附件记录同时指定了图片和文件，未继续发送");
        if(owner==null||owner.isEmpty()||OxConversation.id(entry).isEmpty())throw new IOException("附件缺少稳定的对话归属");
        File root=ownedRoot.getCanonicalFile(),raw=new File(image?entry.imagePath:entry.filePath);
        File file=new File(root,raw.getName());
        if(!file.equals(raw.getCanonicalFile())||!file.equals(file.getCanonicalFile()))throw new IOException("附件不属于当前对话的工作区");
        String name=OxAttachmentFiles.displayName(entry.fileName==null?raw.getName():entry.fileName);
        if(name.getBytes(StandardCharsets.UTF_8).length>4096)throw new IOException("附件名称过长，请另存为较短名称后重新选择");
        String mime=entry.attachmentMime;
        if(mime==null||mime.isEmpty()){
            String lower=name.toLowerCase(Locale.ROOT);
            mime=image?(lower.endsWith(".png")?"image/png":lower.endsWith(".webp")?"image/webp":lower.endsWith(".gif")?"image/gif":"image/jpeg"):"application/octet-stream";
        }
        for(int i=0;i<mime.length();i++)if(mime.charAt(i)<32||mime.charAt(i)>126)throw new IOException("附件格式标识无效");
        if(mime.length()>120)throw new IOException("附件格式标识过长");
        long limit=image?OxAttachmentFiles.IMAGE_LIMIT:OxAttachmentFiles.FILE_LIMIT;
        long bytes=entry.attachmentBytes>=0?entry.attachmentBytes:file.length();
        if(bytes<=0||bytes>limit)throw new IOException("附件为空、不可读取或超过大小上限");
        String digest=entry.attachmentSha256;
        if(digest==null||digest.isEmpty()){
            if(!file.isFile())throw new IOException("旧附件的本地副本已不存在");
            digest=OxAttachmentFiles.sha256(new FileInputStream(file),limit);
        }
        if(!digest.matches("[0-9a-f]{64}"))throw new IOException("附件校验记录无效");
        return new OxHarnessAttachment(root,file,entry,owner,name,mime,image?"image":"file",digest,bytes);
    }

    public JSONObject manifest()throws org.json.JSONException{
        return new JSONObject().put("id",id).put("sha256",sha256).put("bytes",bytes).put("source",source)
                .put("name",name).put("mime",mime).put("kind",kind);
    }
    public String encodedName()throws UnsupportedEncodingException{return URLEncoder.encode(name,"UTF-8").replace("+","%20");}

    /** Complete verification precedes any network write, so changed workspace data is never uploaded. */
    public File stage(File privateDirectory)throws IOException{
        if(!file.equals(file.getCanonicalFile())||!root.equals(file.getCanonicalFile().getParentFile())||!file.isFile())throw new IOException("附件副本已不存在或位置已改变");
        File absolute=privateDirectory.getAbsoluteFile();
        File directory=new File(absolute.getParentFile().getCanonicalFile(),absolute.getName());
        if(!directory.equals(directory.getCanonicalFile()))throw new IOException("附件暂存目录不能是符号链接");
        if(!directory.isDirectory()&&!directory.mkdirs())throw new IOException("无法创建附件暂存目录");
        File staged=File.createTempFile("ox-upload-",".part",directory);boolean verified=false;
        try{
            String actual;
            try(FileOutputStream out=new FileOutputStream(staged);InputStream input=new FileInputStream(file)){
                InputStream tee=new FilterInputStream(input){
                    @Override public int read(byte[] buffer,int start,int count)throws IOException{
                        int n=in.read(buffer,start,count);if(n>0)out.write(buffer,start,n);return n;
                    }
                };
                actual=OxAttachmentFiles.sha256(tee,"image".equals(kind)?OxAttachmentFiles.IMAGE_LIMIT:OxAttachmentFiles.FILE_LIMIT);
                out.getFD().sync();
            }
            if(staged.length()!=bytes||!sha256.equals(actual))throw new IOException("原始附件已被修改，请重新选择发送");
            verified=true;return staged;
        }finally{if(!verified)staged.delete();}
    }
}
