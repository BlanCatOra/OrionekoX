package org.telegram.ox.ui.chat;

import android.app.Activity;
import android.app.Dialog;
import android.content.Context;
import android.content.Intent;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.net.Uri;
import android.os.Bundle;
import android.provider.OpenableColumns;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import org.telegram.ox.OxAgentStore;
import org.telegram.ox.OxRuntime;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.shell.OxMaterial;
import org.telegram.ox.ui.skin.SkinEngine;
import java.io.*;
import java.lang.ref.WeakReference;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.*;

/** SAF result → owned draft → preview → explicit send. No message is stored on selection. */
public final class OxAttachmentController {
    public static final int PICK = 514;
    public interface Send { boolean accept(File file, String name, String mime, boolean image, String sha256, String caption,String messageId,long timestamp); }
    private static final ExecutorService IO = Executors.newSingleThreadExecutor();
    private final Activity activity;
    private final OxChatView chat;
    private final String agentId;
    private final Send send;
    private interface Storage {File directory()throws IOException;}
    private final Storage storage;
    private String kind, uri, caption;
    private String restoredName,restoredMime;
    private String messageId;
    private long timestamp;
    private File draft;
    private Ready ready;
    private Dialog preview;
    private TextView status, details, filename;
    private TextView sendAction;
    private ImageView image;
    private Future<?> job;
    private OxAttachmentGrant.Lease grant;
    private int generation;
    private boolean disposed, committing;

    private static final class Ready {
        File file; String name, mime, sha256, excerpt,warning; Bitmap thumbnail; boolean image;
    }
    public OxAttachmentController(Activity activity,OxChatView chat,String agentId,Send send){
        this(activity,chat,agentId,send,()->OxAgentStore.resolveWorkspace(agentId,"attachments"));
    }
    private OxAttachmentController(Activity activity,OxChatView chat,String owner,Send send,Storage storage){
        this.activity=activity;this.chat=chat;agentId=owner;this.send=send;this.storage=storage;
    }
    public static OxAttachmentController forGroup(Activity activity,OxChatView chat,long group,Send send){
        return new OxAttachmentController(activity,chat,"group:"+org.telegram.ox.OxGroupStore.canonicalId(group),send,()->org.telegram.ox.OxGroupStore.attachmentsDirectory(group));
    }
    /** Only inactive saved previews owned by this Activity are discarded here. */
    public static void discardSaved(Activity activity,Bundle state){
        if(state==null||!state.containsKey("ox.attach.kind"))return;
        OxAttachmentGrant.release(activity.getContentResolver(),OxAttachmentGrant.restore(state));
        try{File file=OxAttachmentFiles.ownedDraft(new File(activity.getFilesDir(),"ox-attachment-drafts"),state.getString("ox.attach.draft"));if(file!=null)file.delete();}catch(IOException ignored){}
    }
    private File directory() { return new File(activity.getFilesDir(), "ox-attachment-drafts"); }

    public void pick(OxAttachPanel.Kind selected) {
        // 支持范围：照片 / 文件 / 贴纸 / 动态图。
        //
        // 其余五项（视频、位置、联系人、音乐、语音）明确说不支持，而不是
        // 静默什么都不做——用户点了要有回应（D04「未支持的类型明确显示，
        // 不能空点成功」）。
        //
        // 提示文案按实际面板列出：原来写「视频、音乐、语音、位置与联系人」，
        // 顺序和分组都跟面板对不上，也没说清到底支持哪几类。
        if (!("file".equals(selected.id) || "photo".equals(selected.id)
                || "sticker".equals(selected.id) || "animation".equals(selected.id))) {
            OxDialog.alert(activity, selected.label + "还不支持",
                    "当前能发送：照片、文件、贴纸、动态图。\n\n"
                            + "视频、位置、联系人、音乐、语音这五类还没做，"
                            + "点了不会发出任何东西。"); return;
        }
        kind=selected.id; caption=chat.draftText();
        messageId=java.util.UUID.randomUUID().toString();timestamp=0;
        try { activity.startActivityForResult(OxAttachPanel.pickerIntent(selected),PICK); }
        catch (android.content.ActivityNotFoundException | SecurityException error) {
            kind=null; OxDialog.alert(activity,"打不开文件选择器","请确认系统文件应用可用，稍后重试。");
        }
    }

    public void result(int result, Intent data) {
        if (result!=Activity.RESULT_OK) { kind=null; return; }
        if (kind==null || data==null || data.getData()==null) {
            kind=null; OxDialog.alert(activity,"没有收到文件","请重新选择一个文件。"); return;
        }
        Uri selected=data.getData(); uri=selected.toString();
        if(!"content".equals(selected.getScheme())){kind=null;uri=null;OxDialog.alert(activity,"无法读取所选文件","请通过系统文件选择器重新选择。");return;}
        grant=OxAttachmentGrant.acquire(activity.getContentResolver(),selected,(data.getFlags() & Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)!=0);
        showPreview(); load();
    }

    public void save(Bundle state) {
        if (kind==null) return;
        OxAttachmentGrant.save(grant,state);
        state.putString("ox.attach.kind",kind); state.putString("ox.attach.uri",uri);
        state.putString("ox.attach.caption",caption); state.putString("ox.attach.agent",agentId);
        state.putString("ox.attach.message.id",messageId);state.putLong("ox.attach.timestamp",timestamp);
        if (draft!=null) state.putString("ox.attach.draft",draft.getPath());
        if(ready!=null){state.putString("ox.attach.name",ready.name);state.putString("ox.attach.mime",ready.mime);}
        else {state.putString("ox.attach.name",restoredName);state.putString("ox.attach.mime",restoredMime);}
    }
    public void restore(Bundle state) {
        if (state==null || !state.containsKey("ox.attach.kind")) return;
        OxAttachmentGrant.Lease restoredGrant=OxAttachmentGrant.restore(state);
        if (!agentId.equals(state.getString("ox.attach.agent"))) {
            OxAttachmentGrant.release(activity.getContentResolver(),restoredGrant);
            OxDialog.alert(activity,"对话对象已变更","这份附件尚未发送，请在当前对话中重新选择。"); return;
        }
        kind=state.getString("ox.attach.kind"); uri=state.getString("ox.attach.uri"); caption=state.getString("ox.attach.caption","");
        restoredName=state.getString("ox.attach.name");restoredMime=state.getString("ox.attach.mime");
        grant=restoredGrant;
        messageId=state.getString("ox.attach.message.id",java.util.UUID.randomUUID().toString());timestamp=state.getLong("ox.attach.timestamp",0);
        try { draft=OxAttachmentFiles.ownedDraft(directory(),state.getString("ox.attach.draft")); }
        catch (IOException ignored) { draft=null; }
        // A pending system picker delivers its result after recreation. Never launch a second picker.
    }
    public void resumePreview(){
        if(!disposed && kind!=null && uri!=null && preview==null){showPreview();load();}
    }
    private void showPreview() {
        LinearLayout body=new LinearLayout(activity); body.setOrientation(LinearLayout.VERTICAL);
        filename=OxAttachmentView.fileNameLabel(activity,"");filename.setVisibility(android.view.View.GONE);body.addView(filename);
        status=text("正在读取附件…",15); status.setContentDescription("附件状态"); body.addView(status);
        image=new ImageView(activity); image.setAdjustViewBounds(true); image.setScaleType(ImageView.ScaleType.FIT_CENTER);
        image.setVisibility(android.view.View.GONE); image.setContentDescription("待发送图片预览");
        LinearLayout.LayoutParams ip=new LinearLayout.LayoutParams(-1,dp(180)); ip.topMargin=dp(16); body.addView(image,ip);
        details=text("",14); details.setTextIsSelectable(true); details.setPadding(0,dp(16),0,dp(12)); body.addView(details);
        TextView message=text(caption==null || caption.isEmpty()?"附言为空": "附言\n"+caption,14);
        message.setTextIsSelectable(true); message.setPadding(0,dp(8),0,dp(16)); body.addView(message);
        preview=OxDialog.formDialogValidated(activity,"发送附件",body,"发送",()->{ commit(); return false; });
        sendAction=findAction(preview.getWindow().getDecorView());
        if(sendAction!=null)sendAction.setEnabled(false);
        preview.setOnDismissListener(dialog->discard());
    }
    private TextView findAction(android.view.View view){
        if(view instanceof TextView && "发送".contentEquals(((TextView)view).getText()))return (TextView)view;
        if(view instanceof android.view.ViewGroup){android.view.ViewGroup group=(android.view.ViewGroup)view;
            for(int i=0;i<group.getChildCount();i++){TextView result=findAction(group.getChildAt(i));if(result!=null)return result;}}
        return null;
    }
    private TextView text(String value,int sp) {
        TextView text=new TextView(activity); text.setText(value); text.setTextSize(sp); text.setLineSpacing(0,1.35f);
        text.setTextColor(OxMaterial.foreground(SkinEngine.isDark())); return text;
    }
    private int dp(int value) { return Math.round(value*activity.getResources().getDisplayMetrics().density); }

    private void load() {
        final Context app=activity.getApplicationContext(); final File folder=directory(), existing=draft;
        final String selectedUri=uri, selectedKind=kind; final int ticket=++generation;
        final String knownName=restoredName,knownMime=restoredMime;
        final WeakReference<OxAttachmentController> owner=new WeakReference<>(this);
        job=IO.submit(()->{
            Ready result=null; String failure=null;
            try { result=read(app,folder,existing,Uri.parse(selectedUri),!"file".equals(selectedKind),knownName,knownMime); }
            catch (Exception e) { failure=e.getMessage()==null?"无法读取这份附件":e.getMessage(); }
            final Ready value=result; final String error=failure;
            OxRuntime.runOnUi(()->{
                OxAttachmentController current=owner.get();
                if (current==null || current.disposed || current.generation!=ticket) {
                    if (value!=null) { if(existing==null)value.file.delete(); if(value.thumbnail!=null)value.thumbnail.recycle(); } return;
                }
                if (value==null) { current.releaseGrant();current.status.setText("读取失败："+error+"\n取消后可重新选择，正文会保留。"); return; }
                current.ready=value; current.draft=value.file;
                current.releaseGrant();
                if(current.sendAction!=null)current.sendAction.setEnabled(true);
                current.filename.setText(value.name);current.filename.setVisibility(android.view.View.VISIBLE);
                current.status.setPadding(0,current.dp(8),0,0);
                current.status.setText(size(value.file.length())+" · "+value.mime);
                current.details.setText(value.image ? "确认后发送原图与附言。动态图片的预览显示首帧。"
                        : value.warning!=null?value.warning:value.excerpt==null ? "此格式没有文本预览，将作为文件发送。" : "文件内容预览\n"+value.excerpt);
                if (value.thumbnail!=null) { current.image.setImageBitmap(value.thumbnail); current.image.setVisibility(android.view.View.VISIBLE); }
            });
        });
    }
    private static Ready read(Context context,File folder,File existing,Uri uri,boolean image,String knownName,String knownMime) throws IOException {
        Ready value=new Ready(); value.image=image;
        String name=knownName==null?"附件":knownName,mime=knownMime;
        if(existing==null){
            mime=context.getContentResolver().getType(uri);
            try (Cursor cursor=context.getContentResolver().query(uri,new String[]{OpenableColumns.DISPLAY_NAME},null,null,null)) {
                if (cursor!=null && cursor.moveToFirst() && !cursor.isNull(0)) name=cursor.getString(0);
            }
        }
        value.name=OxAttachmentFiles.displayName(name); value.mime=mime==null?"application/octet-stream":mime;
        value.file=existing!=null?existing:OxAttachmentFiles.copy(context.getContentResolver().openInputStream(uri),folder,value.name,image?OxAttachmentFiles.IMAGE_LIMIT:OxAttachmentFiles.FILE_LIMIT);
        try {
            if(value.file.length()==0)throw new IOException("文件为空");
            long limit=image?OxAttachmentFiles.IMAGE_LIMIT:OxAttachmentFiles.FILE_LIMIT;
            if(value.file.length()>limit)throw new IOException("文件超过 "+limit/(1024*1024)+" MB");
            if (image) {
                BitmapFactory.Options bounds=new BitmapFactory.Options(); bounds.inJustDecodeBounds=true; BitmapFactory.decodeFile(value.file.getPath(),bounds);
                if (bounds.outWidth<=0 || bounds.outHeight<=0) throw new IOException("这不是可读取的图片");
                value.mime=bounds.outMimeType;
                if (!("image/jpeg".equals(value.mime)||"image/png".equals(value.mime)||"image/webp".equals(value.mime)||"image/gif".equals(value.mime)))
                    throw new IOException("图片格式暂不支持，请选择 JPEG、PNG、WebP 或 GIF");
                value.thumbnail=OxAttachmentImages.decode(value.file,1024);
            } else if (value.mime.startsWith("text/") || value.name.endsWith(".md") || value.name.endsWith(".json")) {
                byte[] bytes=new byte[(int)Math.min(8192,value.file.length())]; int count;
                try (InputStream in=new FileInputStream(value.file)) { count=in.read(bytes); }
                if (count>0){value.excerpt=OxAttachmentFiles.previewUtf8(bytes,count,value.file.length()>count);
                    if(value.excerpt==null)value.warning="无法按 UTF-8 预览，将保留原文件发送。";
                    else if(value.file.length()>count)value.excerpt+="\n…（仅预览开头）";}
            }
            if (Thread.currentThread().isInterrupted()) throw new InterruptedIOException("已取消读取");
            value.sha256=OxAttachmentFiles.sha256(new FileInputStream(value.file),limit);
            return value;
        } catch (IOException | RuntimeException e) { if (existing==null) value.file.delete(); if(value.thumbnail!=null)value.thumbnail.recycle(); throw e; }
        catch(OutOfMemoryError e){if(existing==null)value.file.delete();if(value.thumbnail!=null)value.thumbnail.recycle();throw new IOException("内存不足，请选择更小的图片",e);}
    }

    private void commit() {
        if (ready==null || committing) return;
        if(timestamp==0)timestamp=System.currentTimeMillis();
        committing=true; status.setText("正在发送…"); final Ready value=ready; final int ticket=generation;
        if(sendAction!=null)sendAction.setEnabled(false);
        final File target;
        try { target=storage.directory(); }
        catch (IOException e) { committing=false; if(sendAction!=null)sendAction.setEnabled(true); status.setText("无法保存附件，请重试"); return; }
        WeakReference<OxAttachmentController> owner=new WeakReference<>(this);
        job=IO.submit(()->{
            File result=null; String failure=null;
            try { result=OxAttachmentFiles.commit(value.file,target,value.image?OxAttachmentFiles.IMAGE_LIMIT:OxAttachmentFiles.FILE_LIMIT); }
            catch (IOException e) { failure=e.getMessage(); }
            final File file=result; final String error=failure;
            OxRuntime.runOnUi(()->{
                OxAttachmentController current=owner.get();
                // A promoted copy can already be referenced after an uncertain write acknowledgement.
                // Cancellation stops delivery; it must not remove that workspace file.
                if (current==null || current.disposed || current.generation!=ticket) return;
                current.committing=false;
                if (file==null) { if(current.sendAction!=null)current.sendAction.setEnabled(true); current.status.setText("保存失败："+error+"\n附件和正文已保留，可以重试。"); return; }
                if (!current.send.accept(file,value.name,value.mime,value.image,value.sha256,current.caption==null?"":current.caption,current.messageId,current.timestamp)) {
                    if(current.sendAction!=null)current.sendAction.setEnabled(true); current.status.setText("发送记录未能确认，附件和正文已保留，可以重试。"); return;
                }
                current.chat.clearDraftIfEqual(current.caption); current.preview.dismiss();
            });
        });
    }
    private static String size(long bytes) { return bytes<1024?bytes+" B":String.format(java.util.Locale.ROOT,bytes<1024*1024?"%.1f KB":"%.1f MB",bytes/(bytes<1024*1024?1024.0:1024.0*1024)); }
    private void discard() {
        generation++; if(job!=null)job.cancel(true); if(draft!=null)draft.delete();
        releaseGrant();
        draft=null; ready=null; kind=null; uri=null; committing=false;
        clearPreviewViews();
    }
    public void dispose(boolean changingConfiguration) {
        disposed=true; generation++; if(job!=null)job.cancel(true);
        if(preview!=null) { preview.setOnDismissListener(null); preview.dismiss(); }
        if(!changingConfiguration){if(draft!=null)draft.delete();releaseGrant();}
        ready=null;clearPreviewViews();
    }
    private void clearPreviewViews(){
        if(image!=null)image.setImageDrawable(null);
        preview=null;image=null;status=null;details=null;filename=null;sendAction=null;
    }
    private void releaseGrant(){OxAttachmentGrant.release(activity.getContentResolver(),grant);grant=null;}
}
