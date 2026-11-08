package org.telegram.ox;

import android.util.AtomicFile;
import org.json.JSONArray;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;

/** Shared strict journal for Agent and group conversations. Caller validates the directory. */
public final class OxChatJournal {
    private OxChatJournal() { }
    public interface Mutation { void apply(List<OxChatEntry> entries)throws Exception; }
    public static synchronized List<OxChatEntry> read(File file)throws Exception{
        AtomicFile atomic=new AtomicFile(file);
        try(InputStream input=atomic.openRead()){
            ByteArrayOutputStream bytes=new ByteArrayOutputStream();byte[] buffer=new byte[8192];int n;
            while((n=input.read(buffer))!=-1)bytes.write(buffer,0,n);
            return OxChatEntry.fromJsonArray(new JSONArray(bytes.toString("UTF-8")));
        }catch(FileNotFoundException missing){if(file.exists())throw missing;return new ArrayList<>();}
    }
    public static synchronized boolean update(File file,Mutation mutation){
        AtomicFile atomic=new AtomicFile(file);FileOutputStream output=null;
        try{
            File parent=file.getParentFile();if(!parent.isDirectory()&&!parent.mkdirs())throw new IOException("cannot create chat directory");
            List<OxChatEntry> entries=read(file);mutation.apply(entries);
            byte[] bytes=OxChatEntry.toJsonArray(entries).toString().getBytes(StandardCharsets.UTF_8);
            output=atomic.startWrite();output.write(bytes);atomic.finishWrite(output);output=null;
            try(InputStream input=atomic.openRead()){
                byte[] buffer=new byte[8192];int offset=0,n;
                while(offset<bytes.length){n=input.read(buffer,0,Math.min(buffer.length,bytes.length-offset));if(n<0)throw new IOException("chat write incomplete");
                    for(int i=0;i<n;i++)if(bytes[offset+i]!=buffer[i])throw new IOException("chat write did not persist");offset+=n;}
                if(input.read()!=-1)throw new IOException("chat write length mismatch");
            }
            return true;
        }catch(Exception failure){if(output!=null)atomic.failWrite(output);OxRuntime.e("OxChatJournal.update",failure);return false;}
    }
}
