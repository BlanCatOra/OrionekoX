package org.telegram.ox.ui.chat;

import org.telegram.ox.OxGroupAttachments;
import org.junit.*;
import org.junit.rules.TemporaryFolder;
import java.io.*;
import java.nio.file.Files;
import static org.junit.Assert.*;
public class OxGroupAttachmentsTest {
    @Rule public TemporaryFolder temp=new TemporaryFolder();
    private File verified(File root,String text)throws Exception{File f=File.createTempFile("ox-upload-",".part",root);Files.write(f.toPath(),text.getBytes("UTF-8"));return f;}
    @Test public void publishesACompletePrivateCopyAsANestedWorkingDirectory()throws Exception{
        File cache=temp.newFolder(),recipient=temp.newFolder(),staged=verified(cache,"verified original");File out=OxGroupAttachments.publish(staged,recipient,"group-1-key","input.txt");assertEquals(new File(recipient,"group-1-key/input.txt"),out);assertEquals("verified original",new String(Files.readAllBytes(out.toPath()),"UTF-8"));assertFalse(staged.exists());assertEquals(0,cache.list().length);
    }
    @Test public void existingEditsAreNeverReplacedByOriginalBytes()throws Exception{
        File cache=temp.newFolder(),recipient=temp.newFolder();File a=OxGroupAttachments.publish(verified(cache,"original"),recipient,"group-1-key","input.txt");Files.write(a.toPath(),"member edit".getBytes("UTF-8"));File staged=verified(cache,"original");try{assertEquals(a,OxGroupAttachments.publish(staged,recipient,"group-1-key","input.txt"));assertEquals("member edit",new String(Files.readAllBytes(a.toPath()),"UTF-8"));}finally{staged.delete();}
    }
    @Test public void unrelatedNonemptyDirectoryAndSymlinksArePreserved()throws Exception{
        File cache=temp.newFolder(),recipient=temp.newFolder(),other=temp.newFolder(),dest=new File(recipient,"group-occupied");assertTrue(dest.mkdir());File userFile=new File(dest,"keep.txt");Files.write(userFile.toPath(),"keep".getBytes("UTF-8"));File staged=verified(cache,"input");
        try{OxGroupAttachments.publish(staged,recipient,"group-occupied","input.txt");fail();}catch(IOException expected){}assertEquals("keep",new String(Files.readAllBytes(userFile.toPath()),"UTF-8"));File alias=new File(recipient,"group-alias");Files.createSymbolicLink(alias.toPath(),other.toPath());try{OxGroupAttachments.publish(staged,recipient,"group-alias","input.txt");fail();}catch(IOException expected){}assertEquals(0,other.list().length);assertTrue(staged.exists());
    }
    @Test public void unsafeNamesCannotMoveAnOriginalOrEscapeRecipient()throws Exception{
        File cache=temp.newFolder(),recipient=temp.newFolder(),staged=verified(cache,"input");for(String name:new String[]{"../escape","/escape"})try{OxGroupAttachments.publish(staged,recipient,name,"input.txt");fail();}catch(IOException expected){}assertTrue(staged.exists());assertEquals(0,recipient.list().length);
    }
}
