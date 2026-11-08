package org.telegram.ox.ui.chat;

import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;
import java.io.*;
import java.nio.file.Files;
import static org.junit.Assert.*;

public class OxAttachmentFilesTest {
    @Rule public TemporaryFolder temp = new TemporaryFolder();
    @Test public void copiesExactBytesWithAContainedName() throws Exception {
        File dir = temp.newFolder(); byte[] bytes = "真实附件\nhello".getBytes("UTF-8");
        File out = OxAttachmentFiles.copy(new ByteArrayInputStream(bytes), dir, "../../样本.txt", 64);
        assertEquals(dir.getCanonicalFile(), out.getParentFile()); assertArrayEquals(bytes, Files.readAllBytes(out.toPath()));
    }
    @Test public void acceptsExactLimitButRemovesOversizedPartialFile() throws Exception {
        File dir = temp.newFolder();
        OxAttachmentFiles.copy(new ByteArrayInputStream(new byte[8]), dir, "a", 8);
        try { OxAttachmentFiles.copy(new ByteArrayInputStream(new byte[9]), dir, "b", 8); fail(); } catch (IOException expected) { }
        assertEquals(1, dir.list().length);
    }
    @Test public void emptyInputAndNullInputCannotLeaveAnAttachment() throws Exception {
        File dir = temp.newFolder();
        for (InputStream stream : new InputStream[]{null, new ByteArrayInputStream(new byte[0])}) {
            try { OxAttachmentFiles.copy(stream, dir, "empty", 8); fail(); } catch (IOException expected) { }
        }
        assertEquals(0, dir.list().length);
    }
    @Test public void providerFailureClosesInputAndRemovesPartial() throws Exception {
        File dir = temp.newFolder(); boolean[] closed = {false};
        InputStream in = new InputStream() { int n; public int read() throws IOException { if (n++ > 2) throw new IOException("provider denied"); return 1; } public void close() { closed[0] = true; } };
        try { OxAttachmentFiles.copy(in, dir, "failed", 64); fail(); } catch (IOException expected) { }
        assertTrue(closed[0]); assertEquals(0, dir.list().length);
    }
    @Test public void cancellationCannotPublishThePartialCopy() throws Exception {
        File dir = temp.newFolder(); Thread.currentThread().interrupt();
        try { OxAttachmentFiles.copy(new ByteArrayInputStream(new byte[8]), dir, "cancel", 8); fail(); } catch (InterruptedIOException expected) { } finally { Thread.interrupted(); }
        assertEquals(0, dir.list().length);
    }
    @Test public void repeatedNamesNeverOverwriteOriginalOrEarlierCopy() throws Exception {
        File dir = temp.newFolder(); File a = OxAttachmentFiles.copy(new ByteArrayInputStream(new byte[]{1}), dir, "same.txt", 8);
        File b = OxAttachmentFiles.copy(new ByteArrayInputStream(new byte[]{2}), dir, "same.txt", 8);
        assertNotEquals(a, b); assertEquals(1, Files.readAllBytes(a.toPath())[0]); assertEquals(2, Files.readAllBytes(b.toPath())[0]);
    }
    @Test public void commitFailureKeepsTheDraftForRetry() throws Exception {
        File draft = temp.newFile(); Files.write(draft.toPath(), new byte[]{1,2});
        File blocked = temp.newFile();
        try { OxAttachmentFiles.commit(draft, blocked, 8); fail(); } catch (IOException expected) { }
        assertArrayEquals(new byte[]{1,2}, Files.readAllBytes(draft.toPath()));
    }
    @Test public void restoredPathMustBeAnOwnedRegularFile() throws Exception {
        File root = temp.newFolder(); File outside = temp.newFile(); File inside = new File(root, "draft"); Files.write(inside.toPath(), new byte[]{1});
        assertNull(OxAttachmentFiles.ownedDraft(root, outside.getPath())); assertNull(OxAttachmentFiles.ownedDraft(root, root.getPath()));
        assertNull(OxAttachmentFiles.ownedDraft(root, File.separator));
        assertEquals(inside, OxAttachmentFiles.ownedDraft(root, inside.getPath()));
    }
    @Test public void namesAreBoundedByUtf8BytesAndNeverSpecialDirectories() {
        assertEquals("附件", OxAttachmentFiles.safeName(".."));
        String longName = new String(new char[200]).replace("\0", "猫");
        assertTrue(OxAttachmentFiles.safeName(longName).getBytes(java.nio.charset.StandardCharsets.UTF_8).length <= 180);
        assertFalse(OxAttachmentFiles.safeName("a\nb/c\\d").contains("/"));
    }
    @Test public void utf8PreviewPreservesChineseAndEmoji() throws Exception {
        byte[] bytes="\uFEFF文件🙂\n正文".getBytes("UTF-8");assertEquals("文件🙂\n正文",OxAttachmentFiles.previewUtf8(bytes,bytes.length,false));
    }
    @Test public void clippedPreviewNeverAddsAReplacementCharacter() throws Exception {
        byte[] bytes="A🙂".getBytes("UTF-8");assertEquals("A",OxAttachmentFiles.previewUtf8(bytes,3,true));
        assertNull(OxAttachmentFiles.previewUtf8(bytes,3,false));
    }
    @Test public void nonUtf8BytesAreNotPretendedToBeReadableText(){
        assertNull(OxAttachmentFiles.previewUtf8(new byte[]{65,(byte)0xFF,66},3,false));
    }
    @Test public void repeatedCommitUsesOneStableCopy()throws Exception{
        File draft=temp.newFile();Files.write(draft.toPath(),new byte[]{1,2,3});File dir=temp.newFolder();
        File first=OxAttachmentFiles.commit(draft,dir,8);assertEquals(first,OxAttachmentFiles.commit(draft,dir,8));assertEquals(1,dir.list().length);
    }
    @Test public void retryCannotOverwriteAChangedWorkspaceCopy()throws Exception{
        File draft=temp.newFile();Files.write(draft.toPath(),new byte[]{1,2,3});File dir=temp.newFolder();
        File first=OxAttachmentFiles.commit(draft,dir,8);Files.write(first.toPath(),new byte[]{9,8,7});
        try{OxAttachmentFiles.commit(draft,dir,8);fail();}catch(IOException expected){}
        assertArrayEquals(new byte[]{9,8,7},Files.readAllBytes(first.toPath()));
    }
    @Test public void longDisplayNameSurvivesWhileOwnedNameKeepsExtension()throws Exception{
        String name=new String(new char[100]).replace("\0","照片🙂")+".jpeg";
        assertEquals(name,OxAttachmentFiles.displayName(name));
        File file=OxAttachmentFiles.copy(new ByteArrayInputStream(new byte[]{1,2}),temp.newFolder(),name,8);
        assertTrue(file.getName().endsWith(".jpeg"));
        assertTrue(file.getName().getBytes("UTF-8").length<=217);
        assertFalse(file.getName().contains("\uFFFD"));
    }
    @Test public void nameTruncationNeverSplitsSupplementaryCharacters(){
        String name=new String(new char[100]).replace("\0","🙂")+".json";
        String safe=OxAttachmentFiles.safeName(name);
        assertTrue(safe.endsWith(".json"));
        assertEquals(safe,new String(safe.getBytes(java.nio.charset.StandardCharsets.UTF_8),java.nio.charset.StandardCharsets.UTF_8));
    }
    @Test public void excessiveSuffixCannotDefeatFilesystemBudget()throws Exception{
        String name=new String(new char[300]).replace('\0','x')+"."+new String(new char[300]).replace('\0','y');
        assertTrue(OxAttachmentFiles.safeName(name).getBytes("UTF-8").length<=180);
        assertEquals("附件",OxAttachmentFiles.displayName(" "));
    }
    @Test public void sha256MatchesKnownVectorAtLimitAndClosesSource()throws Exception{
        boolean[] closed={false};InputStream source=new ByteArrayInputStream("abc".getBytes("UTF-8")){public void close(){closed[0]=true;}};
        assertEquals("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",OxAttachmentFiles.sha256(source,3));assertTrue(closed[0]);
    }
    @Test public void verificationRejectsEmptyNullAndOverLimitWithoutAnAcknowledgedDigest()throws Exception{
        for(InputStream source:new InputStream[]{null,new ByteArrayInputStream(new byte[0]),new ByteArrayInputStream(new byte[4])}){
            try{OxAttachmentFiles.sha256(source,3);fail();}catch(IOException expected){}
        }
    }
    @Test public void largeOriginalVerificationRequestsOnlySmallBuffers()throws Exception{
        int[] remaining={8*1024*1024},maximum={0};boolean[] closed={false};
        InputStream source=new InputStream(){public int read(){throw new AssertionError("bulk read expected");}public int read(byte[] out,int start,int count){maximum[0]=Math.max(maximum[0],count);if(remaining[0]==0)return -1;int n=Math.min(count,remaining[0]);java.util.Arrays.fill(out,start,start+n,(byte)7);remaining[0]-=n;return n;}public void close(){closed[0]=true;}};
        String digest=OxAttachmentFiles.sha256(source,8*1024*1024);assertEquals(64,digest.length());assertTrue(maximum[0]<=16384);assertTrue(closed[0]);assertEquals(0,remaining[0]);
    }
    @Test public void cancelledVerificationClosesItsSource()throws Exception{
        boolean[] closed={false};InputStream source=new ByteArrayInputStream(new byte[8]){public void close(){closed[0]=true;}};Thread.currentThread().interrupt();
        try{OxAttachmentFiles.sha256(source,8);fail();}catch(InterruptedIOException expected){}finally{Thread.interrupted();}
        assertTrue(closed[0]);
    }
    @Test public void failedOriginalReadCannotProduceAPartialDigest()throws Exception{
        boolean[] closed={false};InputStream source=new InputStream(){int calls;public int read()throws IOException{if(calls++==0)return 1;throw new IOException("source lost");}public void close(){closed[0]=true;}};
        try{OxAttachmentFiles.sha256(source,16);fail();}catch(IOException expected){assertEquals("source lost",expected.getMessage());}assertTrue(closed[0]);
    }

}
