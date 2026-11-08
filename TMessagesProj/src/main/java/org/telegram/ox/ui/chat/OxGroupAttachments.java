package org.telegram.ox.ui.chat;
import org.telegram.ox.OxChatEntry;
import org.telegram.ox.OxHarnessConversation;
import org.telegram.ox.OxHarnessTransport;
import java.io.*;
import java.util.Locale;
import java.util.UUID;

/** Separate editable recipient copies; group originals never enter a member's tool workspace. */
final class OxGroupAttachments {
    static File owned(File root,String path)throws IOException{
        File directory=root.getCanonicalFile(),raw=new File(path),file=new File(directory,raw.getName());
        if(!file.equals(raw.getCanonicalFile())||!file.equals(file.getCanonicalFile())||!file.isFile())throw new IOException("群聊附件不属于当前群或已不可读取");return file;
    }
    static File workingCopy(File originals,File recipient,long group,OxChatEntry entry)throws Exception{
        OxHarnessAttachment snapshot=OxHarnessAttachment.describe(originals,"group:"+group,entry);
        if(snapshot==null)throw new IOException("缺少群聊附件");
        String extension="bin";int dot=snapshot.name.lastIndexOf('.');
        if(dot>=0){String suffix=snapshot.name.substring(dot+1).toLowerCase(Locale.ROOT);if(suffix.matches("[a-z0-9]{1,12}"))extension=suffix;}
        String directory="group-"+group+"-"+OxHarnessConversation.hash(snapshot.messageId+"\0"+snapshot.sha256),name="input."+extension;
        File root=recipient.getCanonicalFile(),target=new File(root,directory);
        if(!root.isDirectory()&&!root.mkdirs())throw new IOException("无法创建成员附件工作区");
        if(target.exists()||!target.equals(target.getCanonicalFile()))return existing(target,name);
        File staged=snapshot.stage(OxHarnessTransport.stagingDirectory());
        try{return publish(staged,root,directory,name);}finally{staged.delete();}
    }
    /** Directory rename is atomic and cannot replace a nonempty existing working directory. */
    static File publish(File verifiedTemporary,File recipient,String directoryName,String fileName)throws IOException{
        if(!directoryName.matches("[a-zA-Z0-9_-]{1,160}")||!fileName.matches("input\\.[a-z0-9]{1,12}"))throw new IOException("成员附件名称无效");
        if(!verifiedTemporary.getName().startsWith("ox-upload-")||!verifiedTemporary.getName().endsWith(".part")
                ||!verifiedTemporary.equals(verifiedTemporary.getCanonicalFile())||!verifiedTemporary.isFile())throw new IOException("缺少已校验的附件暂存副本");
        File root=recipient.getCanonicalFile(),target=new File(root,directoryName);
        if(target.exists()||!target.equals(target.getCanonicalFile()))return existing(target,fileName);
        File container=new File(verifiedTemporary.getParentFile(),"ox-group-input-"+UUID.randomUUID()+".part");
        if(!container.mkdir())throw new IOException("无法建立成员附件暂存目录");
        File input=new File(container,fileName);
        try{
            if(!verifiedTemporary.renameTo(input))throw new IOException("无法整理成员附件暂存副本");
            if(!container.renameTo(target)){
                if(target.exists())return existing(target,fileName);
                throw new IOException("无法发布成员附件工作副本");
            }
            return existing(target,fileName);
        }finally{if(input.exists())input.delete();container.delete();}
    }
    private static File existing(File directory,String name)throws IOException{
        File target=new File(directory,name);
        if(!directory.equals(directory.getCanonicalFile())||!directory.isDirectory()||!target.equals(target.getCanonicalFile())||!target.isFile())throw new IOException("成员附件工作副本位置无效或不完整");
        return target;
    }
}
