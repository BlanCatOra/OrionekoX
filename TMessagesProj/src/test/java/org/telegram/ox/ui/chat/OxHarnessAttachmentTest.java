package org.telegram.ox.ui.chat;
import org.junit.*;
import org.junit.rules.TemporaryFolder;
import org.telegram.ox.OxChatEntry;
import org.telegram.ox.OxHarnessAttachment;
import java.io.*;
import java.nio.file.Files;
import static org.junit.Assert.*;
public class OxHarnessAttachmentTest {
    @Rule public TemporaryFolder temp=new TemporaryFolder();
    private final String sha="ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";
    private OxChatEntry input(File root)throws Exception{
        File f=new File(root,"owned.txt");Files.write(f.toPath(),"abc".getBytes("UTF-8"));OxChatEntry e=new OxChatEntry("user","附言",1);e.id="m1";e.filePath=f.getPath();e.fileName="中文 a+b.txt";e.attachmentMime="text/plain";e.attachmentSha256=sha;e.attachmentBytes=3;return e;
    }
    @Test public void manifestAndHeaderKeepOriginalNameWithoutLeakingLocalPaths()throws Exception{
        File root=temp.newFolder();OxHarnessAttachment a=OxHarnessAttachment.describe(root,"agent:test",input(root));assertEquals(sha,a.manifest().getString("sha256"));assertEquals(3,a.manifest().getLong("bytes"));assertEquals("中文 a+b.txt",a.name);assertEquals("%E4%B8%AD%E6%96%87%20a%2Bb.txt",a.encodedName());assertFalse(a.manifest().toString().contains(root.getPath()));assertEquals("526b81f614a26c1c5a4d49b90f6d9cfcf6a550f3e7cb20deb735fbc02849c005",a.source);assertEquals("877d8472993738101ee7aec5b064b8366573cce1218ce9d891dd353d171503b0",a.id);
    }
    @Test public void stagingCopiesExactVerifiedBytesBeforeNetworkCanReadThem()throws Exception{
        File root=temp.newFolder(),privateRoot=temp.newFolder();OxChatEntry e=input(root);OxHarnessAttachment a=OxHarnessAttachment.describe(root,"agent:test",e);File staged=a.stage(privateRoot);assertArrayEquals("abc".getBytes("UTF-8"),Files.readAllBytes(staged.toPath()));assertNotEquals(new File(e.filePath),staged);assertArrayEquals("abc".getBytes("UTF-8"),Files.readAllBytes(new File(e.filePath).toPath()));
    }
    @Test public void changedWorkspaceContentsNeverProduceAnUploadCopy()throws Exception{
        File root=temp.newFolder(),privateRoot=temp.newFolder();OxChatEntry e=input(root);OxHarnessAttachment a=OxHarnessAttachment.describe(root,"agent:test",e);Files.write(new File(e.filePath).toPath(),"abd".getBytes("UTF-8"));try{a.stage(privateRoot);fail();}catch(IOException expected){assertTrue(expected.getMessage().contains("已被修改"));}assertEquals(0,privateRoot.list().length);assertArrayEquals("abd".getBytes("UTF-8"),Files.readAllBytes(new File(e.filePath).toPath()));
    }
    @Test public void ownershipAndPerMessageIdentityAreIndependentOfEqualBytes()throws Exception{
        File root=temp.newFolder();OxChatEntry e=input(root);OxHarnessAttachment first=OxHarnessAttachment.describe(root,"agent:test",e);assertEquals(first.id,OxHarnessAttachment.describe(root,"agent:test",e).id);assertNotEquals(first.id,OxHarnessAttachment.describe(root,"group:2:agent:test",e).id);e.id="explicit-new-message";assertNotEquals(first.id,OxHarnessAttachment.describe(root,"agent:test",e).id);
    }
    @Test public void foreignAndSymlinkTargetsAreRejected()throws Exception{
        File root=temp.newFolder(),other=temp.newFolder();OxChatEntry e=input(other);try{OxHarnessAttachment.describe(root,"agent:test",e);fail();}catch(IOException expected){}Files.createSymbolicLink(new File(root,"alias.txt").toPath(),new File(e.filePath).toPath());e.filePath=new File(root,"alias.txt").getPath();try{OxHarnessAttachment.describe(root,"agent:test",e);fail();}catch(IOException expected){}
    }
    @Test public void metadataRemainsUsableForVerifiedRemoteReuseWhenLocalCopyDisappears()throws Exception{
        File root=temp.newFolder();OxChatEntry e=input(root);assertTrue(new File(e.filePath).delete());OxHarnessAttachment a=OxHarnessAttachment.describe(root,"agent:test",e);assertEquals(sha,a.sha256);assertEquals(3,a.bytes);try{a.stage(temp.newFolder());fail();}catch(IOException expected){}
    }
    @Test public void legacyDigestIsDerivedFromOwnedBytesWithoutInventingImportHistory()throws Exception{
        File root=temp.newFolder();OxChatEntry e=input(root);e.attachmentSha256=null;e.attachmentBytes=-1;OxHarnessAttachment a=OxHarnessAttachment.describe(root,"agent:test",e);assertEquals(sha,a.sha256);assertEquals(3,a.bytes);assertNull(e.attachmentSha256);assertEquals(-1,e.attachmentBytes);
    }
    @Test public void directoryAliasesInAndroidParentsAreAllowedButStagingSymlinksAreNot()throws Exception{
        File root=temp.newFolder(),parent=temp.newFolder();OxHarnessAttachment a=OxHarnessAttachment.describe(root,"agent:test",input(root));File alias=new File(temp.getRoot(),"parent-alias");Files.createSymbolicLink(alias.toPath(),parent.toPath());File staged=a.stage(new File(alias,"cache"));assertEquals(new File(parent,"cache").getCanonicalFile(),staged.getParentFile());File unsafe=new File(parent,"unsafe");Files.createSymbolicLink(unsafe.toPath(),root.toPath());try{a.stage(unsafe);fail();}catch(IOException expected){}
    }
    @Test public void cancellingStagingKeepsOriginalAndRemovesPrivatePartial()throws Exception{
        File root=temp.newFolder(),privateRoot=temp.newFolder();OxChatEntry e=input(root);OxHarnessAttachment a=OxHarnessAttachment.describe(root,"agent:test",e);Thread.currentThread().interrupt();
        try{a.stage(privateRoot);fail();}catch(InterruptedIOException expected){}finally{Thread.interrupted();}
        assertEquals(0,privateRoot.list().length);assertArrayEquals("abc".getBytes("UTF-8"),Files.readAllBytes(new File(e.filePath).toPath()));
    }

}
