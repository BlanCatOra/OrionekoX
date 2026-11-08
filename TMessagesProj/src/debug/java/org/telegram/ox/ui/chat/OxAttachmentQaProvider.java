package org.telegram.ox.ui.chat;

import android.database.Cursor;
import android.database.MatrixCursor;
import android.os.CancellationSignal;
import android.os.ParcelFileDescriptor;
import android.provider.DocumentsContract;
import android.provider.DocumentsProvider;
import java.io.*;

/** Debug-only DocumentsUI source. All documents are generated test assets. */
public final class OxAttachmentQaProvider extends DocumentsProvider {
    private static final String[] MEDIA={"exif-1","exif-2","exif-3","exif-4","exif-5","exif-6","exif-7","exif-8","format-webp","format-gif","large-valid","exif-webp","long-name"};
    private static final String[] DOC={"document_id","_display_name","mime_type","flags","_size","last_modified"};
    @Override public boolean onCreate(){return true;}
    @Override public Cursor queryRoots(String[] projection){
        String[] columns=projection!=null?projection:new String[]{"root_id","document_id","title","flags","mime_types","available_bytes"};
        MatrixCursor cursor=new MatrixCursor(columns);MatrixCursor.RowBuilder row=cursor.newRow();
        for(String col:columns){Object value=null;if(col.equals("root_id")||col.equals("document_id"))value="qa-root";else if(col.equals("title"))value="Ox 附件回归";else if(col.equals("flags"))value=DocumentsContract.Root.FLAG_LOCAL_ONLY;else if(col.equals("mime_types"))value="*/*";else if(col.equals("available_bytes"))value=1024L*1024*1024;row.add(value);}return cursor;
    }
    @Override public Cursor queryDocument(String id,String[] projection)throws FileNotFoundException {MatrixCursor cursor=new MatrixCursor(projection!=null?projection:DOC);add(cursor,id);return cursor;}
    @Override public Cursor queryChildDocuments(String id,String[] projection,String sort)throws FileNotFoundException {
        MatrixCursor cursor=new MatrixCursor(projection!=null?projection:DOC);
        if(id.equals("media-root")){for(String file:MEDIA)add(cursor,file);}
        else{add(cursor,"media-root");for(String file:new String[]{"image","text","broken","empty","large","denied","file-64m"})add(cursor,file);}return cursor;
    }
    private String name(String id){
        if(id.equals("media-root"))return "R3 图片格式";
        if(id.equals("file-64m"))return "R3-64MB.bin";
        if(id.startsWith("exif-"))return id+ (id.equals("exif-webp")?".webp":".jpeg");
        if(id.equals("format-webp"))return "format.webp";
        if(id.equals("format-gif"))return "animated.gif";
        if(id.equals("large-valid"))return "large-valid.png";
        if(id.equals("long-name"))return "R3-"+new String(new char[100]).replace("\0","文件🙂")+".json";
        return id.equals("image")?"R3-图像.png":id.equals("text")?"R3-文件.txt":id.equals("broken")?"R3-损坏.png":id.equals("empty")?"R3-空文件.txt":id.equals("large")?"R3-超过16MB.png":id.equals("denied")?"R3-拒绝读取.txt":"Ox 附件回归";
    }
    private void add(MatrixCursor cursor,String id)throws FileNotFoundException {
        boolean root=id.equals("qa-root")||id.equals("media-root");File file=root?null:source(id);MatrixCursor.RowBuilder row=cursor.newRow();
        for(String col:cursor.getColumnNames()){Object value=null;if(col.equals("document_id"))value=id;else if(col.equals("_display_name"))value=name(id);else if(col.equals("mime_type"))value=root?DocumentsContract.Document.MIME_TYPE_DIR:id.equals("format-webp")||id.equals("exif-webp")?"image/webp":id.startsWith("exif-")?"image/jpeg":id.equals("format-gif")?"image/gif":id.equals("image")||id.equals("broken")||id.equals("large")||id.equals("large-valid")?"image/png":id.equals("long-name")||id.equals("file-64m")?"application/octet-stream":"text/plain";else if(col.equals("flags"))value=0;else if(col.equals("_size"))value=root?0:file.length();else if(col.equals("last_modified"))value=0L;row.add(value);}
    }
    private File source(String id)throws FileNotFoundException {
        if(java.util.Arrays.asList(MEDIA).contains(id)){
            File media=new File(new File(getContext().getFilesDir(),"ox-attachment-qa-media"),id);
            if(!media.isFile())throw new FileNotFoundException("Missing controlled asset: "+id);return media;
        }
        if(!java.util.Arrays.asList("image","text","broken","empty","large","denied","file-64m").contains(id))throw new FileNotFoundException(id);
        File dir=new File(getContext().getFilesDir(),"ox-attachment-qa-source");dir.mkdirs();File file=new File(dir,name(id));
        if(!file.exists())try(FileOutputStream out=new FileOutputStream(file)){
            if(id.equals("image")){android.graphics.Bitmap bitmap=android.graphics.Bitmap.createBitmap(32,24,android.graphics.Bitmap.Config.ARGB_8888);bitmap.eraseColor(0xFF62A9DB);bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG,100,out);bitmap.recycle();}
            else if(id.equals("file-64m")){byte[] chunk=new byte[65536];for(int j=0;j<chunk.length;j++)chunk[j]=(byte)j;for(int i=0;i<1024;i++)out.write(chunk);}
            else if(id.equals("large")){byte[] chunk=new byte[1024*1024];for(int i=0;i<17;i++)out.write(chunk);}
            else if(!id.equals("empty"))out.write((id.equals("text")?"R3_ATTACHMENT_REAL_CONTENT\n附件真实内容 · 中文🙂\n":"NOT_AN_IMAGE").getBytes(java.nio.charset.StandardCharsets.UTF_8));
        }catch(IOException error){throw new FileNotFoundException(error.getMessage());}
        return file;
    }
    @Override public ParcelFileDescriptor openDocument(String id,String mode,CancellationSignal signal)throws FileNotFoundException {if(id.equals("denied"))throw new FileNotFoundException("QA_READ_DENIED");return ParcelFileDescriptor.open(source(id),ParcelFileDescriptor.MODE_READ_ONLY);}
}
