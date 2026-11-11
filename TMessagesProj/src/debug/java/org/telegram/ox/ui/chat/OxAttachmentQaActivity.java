package org.telegram.ox.ui.chat;

import android.app.Dialog;
import android.content.*;
import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;
import org.json.*;
import org.telegram.ox.*;
import org.telegram.ox.OxAttachmentFiles;
import java.io.*;
import java.lang.reflect.Field;
import java.nio.charset.StandardCharsets;
import java.util.List;

/** Exercises the production Activity, picker callback, preview and runtime with one isolated Agent. */
public final class OxAttachmentQaActivity extends OxChatActivity {
    private static final String ID="qa-r3-attachment";
    private static float fontScale=1;
    private BroadcastReceiver receiver;
    @Override protected void attachBaseContext(Context base){
        android.content.res.Configuration config=new android.content.res.Configuration(base.getResources().getConfiguration());
        config.fontScale=fontScale;super.attachBaseContext(base.createConfigurationContext(config));
    }
    @Override protected void onCreate(Bundle state){
        OxAgent agent=new OxAgent();agent.id=ID;agent.name="附件回归";agent.baseUrl="http://127.0.0.1:8766/v1";agent.apiKey="qa-local-only";agent.model="qa-attachment-model";agent.agentsMd="Reply using the local attachment fixture.";OxAgentStore.saveAgent(agent);
        if(state==null&&getIntent().getBooleanExtra("clear",false))OxAgentStore.saveChat(ID,new java.util.ArrayList<>());
        getIntent().putExtra("agent_id",ID);super.onCreate(state);
        if(state==null){Bundle draft=new Bundle();draft.putString("ox.chat.draft","待发正文 αβ🙂\n第二行");draft.putInt("ox.chat.selection.start",2);draft.putInt("ox.chat.selection.end",6);chat().restoreDraft(draft);}
        receiver=new BroadcastReceiver(){@Override public void onReceive(Context context,Intent intent){command(intent);}};
        IntentFilter filter=new IntentFilter(getPackageName()+".ATTACHMENT_QA");
        if(android.os.Build.VERSION.SDK_INT>=33)registerReceiver(receiver,filter,Context.RECEIVER_EXPORTED);else registerReceiver(receiver,filter);
    }
    @Override protected void onDestroy(){if(receiver!=null)unregisterReceiver(receiver);super.onDestroy();}
    private Object field(Object owner,String name)throws Exception {Field f=owner instanceof OxChatActivity?OxChatActivity.class.getDeclaredField(name):owner.getClass().getDeclaredField(name);f.setAccessible(true);return f.get(owner);}
    private OxChatView chat(){try{return (OxChatView)field(this,"chat");}catch(Exception error){throw new RuntimeException(error);}}
    private TextView text(View view,String label){if(view instanceof TextView&&label.contentEquals(((TextView)view).getText()))return (TextView)view;if(view instanceof ViewGroup)for(int i=0;i<((ViewGroup)view).getChildCount();i++){TextView found=text(((ViewGroup)view).getChildAt(i),label);if(found!=null)return found;}return null;}
    private void command(Intent intent){try{
        String op=intent.getStringExtra("op"),nonce=intent.getStringExtra("nonce");
        Object controller=field(this,"attachmentDraft");Dialog dialog=(Dialog)field(controller,"preview");
        if("attach".equals(op)){chat().attachmentAnchor().performClick();return;}
        if("recreate".equals(op)){recreate();return;}
        if("font2".equals(op)||"font1".equals(op)){fontScale="font2".equals(op)?2:1;recreate();return;}
        if("clear_grants".equals(op)){for(android.content.UriPermission permission:getContentResolver().getPersistedUriPermissions())
            getContentResolver().releasePersistableUriPermission(permission.getUri(),(permission.isReadPermission()?Intent.FLAG_GRANT_READ_URI_PERMISSION:0)|(permission.isWritePermission()?Intent.FLAG_GRANT_WRITE_URI_PERMISSION:0));return;}
        if("precommit_same".equals(op)){
            Object ready=field(controller,"ready");boolean image=(Boolean)field(ready,"image");
            File file=OxAttachmentFiles.commit((File)field(ready,"file"),OxAgentStore.resolveWorkspace(ID,"attachments"),image?OxAttachmentFiles.IMAGE_LIMIT:OxAttachmentFiles.FILE_LIMIT);
            String caption=(String)field(controller,"caption"),name=(String)field(ready,"name");
            OxChatEntry entry=new OxChatEntry("user",caption,(Long)field(controller,"timestamp"),image?file.getPath():null);
            entry.id=(String)field(controller,"messageId");entry.fileName=name;entry.filePath=image?null:file.getPath();if(!image&&caption.isEmpty())entry.content="📎 "+name;
            if(!OxAgentStore.appendChatChecked(ID,entry))throw new IOException("precommit failed");return;
        }
        if("lease_check".equals(op)){
            android.net.Uri uri=android.net.Uri.parse((String)field(controller,"uri"));JSONObject results=new JSONObject();
            results.put("released_after_import",!OxAttachmentGrant.hasRead(getContentResolver(),uri));
            OxAttachmentGrant.Lease first=OxAttachmentGrant.acquire(getContentResolver(),uri,true),second=OxAttachmentGrant.acquire(getContentResolver(),uri,true);
            results.put("acquired_real_read",OxAttachmentGrant.hasRead(getContentResolver(),uri));
            OxAttachmentGrant.release(getContentResolver(),first);results.put("second_import_keeps_grant",OxAttachmentGrant.hasRead(getContentResolver(),uri));
            Bundle saved=new Bundle();OxAttachmentGrant.save(second,saved);OxAttachmentGrant.Lease restored=OxAttachmentGrant.restore(saved);
            OxAttachmentGrant.release(getContentResolver(),restored);results.put("restored_lease_releases_once",!OxAttachmentGrant.hasRead(getContentResolver(),uri));
            OxAttachmentGrant.release(getContentResolver(),second);results.put("repeated_release_is_safe",!OxAttachmentGrant.hasRead(getContentResolver(),uri));
            getContentResolver().takePersistableUriPermission(uri,Intent.FLAG_GRANT_READ_URI_PERMISSION);
            OxAttachmentGrant.Lease borrowed=OxAttachmentGrant.acquire(getContentResolver(),uri,true);OxAttachmentGrant.release(getContentResolver(),borrowed);
            results.put("preexisting_grant_preserved",OxAttachmentGrant.hasRead(getContentResolver(),uri));
            getContentResolver().releasePersistableUriPermission(uri,Intent.FLAG_GRANT_READ_URI_PERMISSION);
            File folder=new File(getFilesDir(),"ox-attachment-qa");folder.mkdirs();try(FileOutputStream output=new FileOutputStream(new File(folder,"grant-checks.json"))){output.write(results.toString().getBytes(StandardCharsets.UTF_8));output.getFD().sync();}return;
        }
        if("send".equals(op)||"cancel".equals(op)){if(dialog!=null){TextView button=text(dialog.getWindow().getDecorView(),"send".equals(op)?"发送":"取消");if(button!=null)button.performClick();}return;}
        if("break_save".equals(op)){File file=new File(OxAgentStore.root(),ID+"/chat.json");File backup=new File(file.getPath()+".qa-before");if(file.isFile()&&!file.renameTo(backup))throw new IOException("backup failed");if(!file.mkdir())throw new IOException("cannot block save");return;}
        if("restore_save".equals(op)){File file=new File(OxAgentStore.root(),ID+"/chat.json"),backup=new File(file.getPath()+".qa-before");if(file.isDirectory()&&!file.delete())throw new IOException("cannot restore");if(backup.exists()&&!backup.renameTo(file))throw new IOException("restore failed");return;}
        Bundle draft=new Bundle();chat().saveDraft(draft);JSONObject receipt=new JSONObject().put("nonce",nonce).put("draft",draft.getString("ox.chat.draft")).put("selection_start",draft.getInt("ox.chat.selection.start")).put("selection_end",draft.getInt("ox.chat.selection.end"));
        receipt.put("font_scale",getResources().getConfiguration().fontScale);
        int visibleUsers=0;for(ChatMessage message:chat().adapter().items())if("user".equals(message.entry.role))visibleUsers++;receipt.put("visible_user_count",visibleUsers);
        receipt.put("uri",field(controller,"uri"));JSONArray permissions=new JSONArray();for(android.content.UriPermission permission:getContentResolver().getPersistedUriPermissions())permissions.put(permission.getUri().toString());receipt.put("persisted_grants",permissions);
        receipt.put("preview",dialog!=null&&dialog.isShowing());TextView status=(TextView)field(controller,"status"),filename=(TextView)field(controller,"filename");
        receipt.put("status",(filename!=null&&filename.getVisibility()==View.VISIBLE?filename.getText()+"\n":"")+(status==null?"":status.getText().toString()));
        if(filename!=null)receipt.put("filename_lines",filename.getLineCount()).put("filename_max_lines",filename.getMaxLines()).put("filename_height",filename.getHeight()).put("filename_line_height",filename.getLineHeight());
        android.widget.ImageView previewImage=(android.widget.ImageView)field(controller,"image");receipt.put("preview_bitmap",bitmap(previewImage));
        JSONArray media=new JSONArray();collectMedia(getWindow().getDecorView(),media);receipt.put("media_rows",media);
        TextView details=(TextView)field(controller,"details");receipt.put("details",details==null?"":details.getText().toString());
        TextView action=(TextView)field(controller,"sendAction");receipt.put("send_enabled",action!=null&&action.isEnabled());
        File staged=(File)field(controller,"draft");receipt.put("staged",staged==null?JSONObject.NULL:staged.getPath()).put("ready",field(controller,"ready")!=null);
        JSONArray messages=new JSONArray();for(OxChatEntry entry:OxAgentStore.loadChat(ID)){JSONObject value=new JSONObject().put("id",entry.id).put("role",entry.role).put("content",entry.content).put("image",entry.imagePath).put("file",entry.filePath).put("name",entry.fileName);String path=entry.imagePath!=null?entry.imagePath:entry.filePath;if(path!=null){File file=new File(path);value.put("exists",file.isFile()).put("bytes",file.length());File resolved=OxAgentStore.resolveWorkspace(ID,"attachments/"+file.getName());value.put("inside_workspace",resolved.equals(file));}messages.put(value);}receipt.put("messages",messages);
        File folder=new File(getFilesDir(),"ox-attachment-qa");folder.mkdirs();try(FileOutputStream output=new FileOutputStream(new File(folder,"state.json"))){output.write(receipt.toString().getBytes(StandardCharsets.UTF_8));output.getFD().sync();}
    }catch(Exception error){throw new RuntimeException(error);}}

    private JSONObject bitmap(android.widget.ImageView image)throws JSONException{
        JSONObject value=new JSONObject();
        if(image==null||!(image.getDrawable() instanceof android.graphics.drawable.BitmapDrawable))return value;
        android.graphics.Bitmap bitmap=((android.graphics.drawable.BitmapDrawable)image.getDrawable()).getBitmap();
        if(bitmap==null||bitmap.isRecycled())return value;
        value.put("width",bitmap.getWidth()).put("height",bitmap.getHeight());
        JSONArray colors=new JSONArray();for(float[] p:new float[][]{{.25f,.25f},{.75f,.25f},{.25f,.75f},{.75f,.75f}})
            colors.put(bitmap.getPixel((int)(p[0]*bitmap.getWidth()),(int)(p[1]*bitmap.getHeight()))&0xffffff);
        return value.put("quadrants",colors);
    }
    private void collectMedia(View view,JSONArray out)throws Exception{
        if(view instanceof OxAttachmentView&&view.getVisibility()==View.VISIBLE){
            android.widget.ImageView image=(android.widget.ImageView)field(view,"image");TextView label=(TextView)field(view,"label"),meta=(TextView)field(view,"meta");
            Dialog viewer=(Dialog)field(view,"viewer");JSONObject item=new JSONObject().put("label",label.getText()+"\n"+meta.getText()).put("description",view.getContentDescription()).put("bitmap",bitmap(image))
                .put("width",view.getWidth()).put("height",view.getHeight()).put("shown",view.isShown()).put("viewer",viewer!=null&&viewer.isShowing());
            if(viewer!=null&&viewer.isShowing()){View decor=viewer.getWindow().getDecorView();item.put("viewer_bitmap",bitmap(findImage(decor))).put("viewer_text",allText(decor));}
            out.put(item);
        }
        if(view instanceof ViewGroup)for(int i=0;i<((ViewGroup)view).getChildCount();i++)collectMedia(((ViewGroup)view).getChildAt(i),out);
    }
    private android.widget.ImageView findImage(View view){
        if(view instanceof android.widget.ImageView&&"附件大图".equals(view.getContentDescription()))return (android.widget.ImageView)view;
        if(view instanceof ViewGroup)for(int i=0;i<((ViewGroup)view).getChildCount();i++){android.widget.ImageView found=findImage(((ViewGroup)view).getChildAt(i));if(found!=null)return found;}return null;
    }
    private String allText(View view){StringBuilder result=new StringBuilder();if(view instanceof TextView)result.append(((TextView)view).getText()).append('\n');
        if(view instanceof ViewGroup)for(int i=0;i<((ViewGroup)view).getChildCount();i++)result.append(allText(((ViewGroup)view).getChildAt(i)));return result.toString();}
}
