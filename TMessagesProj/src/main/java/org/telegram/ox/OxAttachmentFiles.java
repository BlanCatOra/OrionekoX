package org.telegram.ox;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InterruptedIOException;
import java.util.UUID;

/** Owns only the imported copy. Original provider documents are never modified. */
public final class OxAttachmentFiles {
    public static final long IMAGE_LIMIT = 16L * 1024 * 1024;
    public static final long FILE_LIMIT = 64L * 1024 * 1024;
    private OxAttachmentFiles() { }

    /** Streams and closes the source; callers never need a 64MB byte array to verify an original. */
    public static String sha256(InputStream source,long limit)throws IOException{
        try(InputStream input=source){
            if(input==null)throw new IOException("无法读取待验证的附件");
            java.security.MessageDigest digest;
            try{digest=java.security.MessageDigest.getInstance("SHA-256");}
            catch(java.security.GeneralSecurityException error){throw new IOException("无法验证附件完整性",error);}
            byte[] buffer=new byte[16384];long total=0;int n;
            while((n=input.read(buffer))!=-1){
                if(Thread.currentThread().isInterrupted())throw new InterruptedIOException("已取消验证附件");
                if(n==0)continue;
                if(n>limit-total)throw new IOException("附件超过验证大小上限");
                digest.update(buffer,0,n);total+=n;
            }
            if(total==0)throw new IOException("附件为空");
            StringBuilder hex=new StringBuilder(64);
            for(byte value:digest.digest())hex.append(Character.forDigit((value>>>4)&15,16)).append(Character.forDigit(value&15,16));
            return hex.toString();
        }
    }

    public static String displayName(String name) {
        String safe = name == null ? "" : name.replaceAll("[\\p{Cntrl}/\\\\:*?\"<>|]", "_").trim();
        if (safe.isEmpty() || safe.equals(".") || safe.equals("..")) safe = "附件";
        return safe;
    }

    public static String safeName(String name) {
        String safe = displayName(name);
        if (utf8Length(safe) <= 180) return safe;
        // Only the owned filesystem name is shortened. Keep useful extensions and
        // whole code points; the original display name travels with the message.
        int dot = safe.lastIndexOf('.');
        String suffix = dot > 0 && utf8Length(safe.substring(dot)) <= 32 ? safe.substring(dot) : "";
        String stem = suffix.isEmpty() ? safe : safe.substring(0, dot);
        int budget = 180 - utf8Length(suffix), end = 0, used = 0;
        while (end < stem.length()) {
            int cp = stem.codePointAt(end);
            int bytes = cp <= 0x7f ? 1 : cp <= 0x7ff ? 2 : cp <= 0xffff ? 3 : 4;
            if (used + bytes > budget) break;
            used += bytes; end += Character.charCount(cp);
        }
        return stem.substring(0, end) + suffix;
    }

    private static int utf8Length(String value) {
        return value.getBytes(java.nio.charset.StandardCharsets.UTF_8).length;
    }

    public static File copy(InputStream input, File directory, String displayName, long limit) throws IOException {
        File result = new File(directory, UUID.randomUUID() + "_" + safeName(displayName));
        return copyInto(input,directory,result,limit);
    }
    private static File copyInto(InputStream input,File directory,File result,long limit)throws IOException{
        if (input == null) throw new IOException("无法读取文件，可能已失去访问权限");
        File partial = new File(result.getPath() + ".part");
        boolean complete = false;
        try (InputStream in = input) {
            if (!directory.isDirectory() && !directory.mkdirs()) throw new IOException("无法创建附件目录");
            try (FileOutputStream out = new FileOutputStream(partial)) {
                byte[] buffer = new byte[16384]; long total = 0; int count;
                while ((count = in.read(buffer)) != -1) {
                    if (Thread.currentThread().isInterrupted()) throw new InterruptedIOException("已取消读取");
                    if (count == 0) continue;
                    if (count > limit - total) throw new IOException("文件超过 " + limit / (1024 * 1024) + " MB");
                    out.write(buffer, 0, count); total += count;
                }
                if (total == 0) throw new IOException("文件为空");
                out.getFD().sync();
            }
            if (!partial.renameTo(result)) throw new IOException("无法保存附件副本");
            complete = true; return result;
        } finally {
            if (!complete) partial.delete();
        }
    }

    /** Copy first, then publish. A failed commit leaves the draft available for retry. */
    public static File commit(File draft, File directory, long limit) throws IOException {
        if(draft.length()==0)throw new IOException("文件为空");
        if(draft.length()>limit)throw new IOException("文件超过 "+limit/(1024*1024)+" MB");
        File result=new File(directory,draft.getName());
        if(result.exists()){
            if(!result.isFile()||result.length()!=draft.length())throw new IOException("附件副本已被修改，请重新选择");
            try(InputStream a=new FileInputStream(draft);InputStream b=new FileInputStream(result)){
                byte[] left=new byte[16384],right=new byte[16384];int n;
                while((n=a.read(left))!=-1){int count=0;while(count<n){int more=b.read(right,count,n-count);if(more<0)throw new IOException("附件副本不完整");count+=more;}
                    for(int i=0;i<n;i++)if(left[i]!=right[i])throw new IOException("附件副本已被修改，请重新选择");}
            }
            return result;
        }
        return copyInto(new FileInputStream(draft),directory,result,limit);
    }

    public static File ownedDraft(File directory, String path) throws IOException {
        if (path == null) return null;
        File file = new File(path).getCanonicalFile();
        return directory.getCanonicalFile().equals(file.getParentFile()) && file.isFile() ? file : null;
    }
    /** A clipped UTF-8 sequence may end mid-character; malformed bytes are never displayed as text. */
    public static String previewUtf8(byte[] bytes,int count,boolean clipped){
        java.nio.charset.CharsetDecoder decoder=java.nio.charset.StandardCharsets.UTF_8.newDecoder();
        java.nio.CharBuffer chars=java.nio.CharBuffer.allocate(count);
        java.nio.charset.CoderResult result=decoder.decode(java.nio.ByteBuffer.wrap(bytes,0,count),chars,!clipped);
        if(result.isError())return null;
        chars.flip();String value=chars.toString();return value.startsWith("\uFEFF")?value.substring(1):value;
    }
}
