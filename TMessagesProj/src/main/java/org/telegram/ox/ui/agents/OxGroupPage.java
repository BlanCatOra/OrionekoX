package org.telegram.ox.ui.agents;

import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxAgent;
import org.telegram.ox.OxChatSession;
import org.telegram.ox.OxConversation;
import org.telegram.ox.OxAgentStore;
import org.telegram.ox.OxChatEntry;
import org.telegram.ox.OxGroupStore;
import org.telegram.ox.OxMode;
import org.telegram.ox.OxRuntime;
import org.telegram.ox.ui.chat.OxChatView;
import org.telegram.ox.ui.chat.ChatMessage;
import org.telegram.ox.ui.chat.MessageActions;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.settings.OxPages;
import org.telegram.ox.ui.settings.OxRows;
import org.telegram.ox.ui.shell.OxMaterialScene;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.HashMap;
import android.widget.TextView;

/**
 * 群组页：一个群里的多个 Agent 一起回话。
 *
 * <p><b>为什么需要这一页</b>：{@link OxGroupStore}（225 行，成员的增删、
 * 每个群的对话日志、本地创建标记）和 {@link OxGroupView}（260 行，成员列表、
 * 拉人按钮、Agent 回复区）都在 P6 前就写好了，但它们唯一的引用方是
 * Telegram 侧的 {@code MessagesController} / {@code SendMessagesHelper} /
 * {@code ProfileActivity} —— 那些文件随 P6 删掉之后，群组功能就只剩下
 * 一堆没人调用的数据层。清单 P9-1 里「群组：创建 / 成员 / 多 Agent 对话」
 * 这一项等于没了。
 *
 * <p>这一页把它接回来：
 * <ol>
 *   <li><b>列表</b> —— {@link OxGroupStore#chatIds()} 里的每个群，显示名字与人数</li>
 *   <li><b>创建</b> —— 起名 → 生成一个负的 chatId（跟 Telegram 群一样的编码习惯）
 *       → 标记为本地创建</li>
 *   <li><b>成员</b> —— 拉 Agent 进来 / 踢出去，走 {@link OxGroupView}</li>
 *   <li><b>多 Agent 对话</b> —— 用户发一句话，按成员顺序交给每个 Agent 各回一次，
 *       每条回复标上发言者。这是「多 Agent」的本义：不是让一个 Agent 扮演多个角色，
 *       而是真有几个不同配置的 Agent 各自回话。</li>
 * </ol>
 *
 * <pre>
 * adb shell am start -n &lt;pkg&gt;/org.telegram.ox.ui.agents.OxGroupPage
 * </pre>
 */
public class OxGroupPage extends org.telegram.ox.ui.shell.OxMaterialActivity {

    /** 从外部指定要打开哪个群。 */
    public static final String EXTRA_CHAT_ID = "chat_id";

    /** 当前打开的群；0 表示停在列表。 */
    private long chatId;

    @Nullable private LinearLayout column;
    @Nullable private ScrollView scroll;
    private OxChatSession conversation;
    private OxChatSession.Observer observer;
    private boolean started,observing;
    private long renderedVersion=-1;
    private OxChatView groupChat;
    private org.telegram.ox.ui.chat.OxAttachmentController groupAttachment;
    private long renderedGroupId;
    private android.app.Dialog membersDialog;
    private String renderedError="";
    private android.app.Dialog permissionDialog;
    private String questionId;
    private final Map<Long,Bundle> drafts=new HashMap<>();

    @Override
    protected void onCreate(@Nullable Bundle b) {
        super.onCreate(b);
        chatId=b!=null?b.getLong("group.id",0):getIntent().getLongExtra(EXTRA_CHAT_ID,0L);
        if(b!=null){Bundle saved=b.getBundle("group.drafts");if(saved!=null)for(String key:saved.keySet())drafts.put(Long.parseLong(key),saved.getBundle(key));}
        build();
    }

    @Override
    protected void onResume() {
        super.onResume();
        rebuild();
    }

    // ══════════════════════════════════════════════════════════
    // 骨架
    // ══════════════════════════════════════════════════════════

    private void build() {
        rememberDraft();disposeAttachment(true);releaseConversation();groupChat=null;
        if(chatId!=0){
            conversation=OxChatSession.openGroup(chatId);observer=this::renderConversation;
            groupChat=new OxChatView(this);groupChat.adapter().setDialogId("group:"+OxGroupStore.canonicalId(chatId));groupChat.setTitle(titleFor());groupChat.restoreDraft(drafts.get(chatId));
            groupChat.setOnBack(this::onBack);groupChat.setOnMore(this::showMembers);
            groupChat.setOnSend(this::sendToGroup);
            renderedGroupId=chatId;
            final long attachmentGroup=chatId;final OxChatSession attachmentSession=conversation;final OxChatView attachmentChat=groupChat;
            groupAttachment=org.telegram.ox.ui.chat.OxAttachmentController.forGroup(this,groupChat,chatId,(file,name,mime,image,digest,caption,messageId,timestamp)->{
                if(conversation!=attachmentSession||groupChat!=attachmentChat||OxGroupStore.canonicalId(chatId)!=OxGroupStore.canonicalId(attachmentGroup))return false;
                return sendGroupAttachment(file,name,mime,image,digest,caption,messageId,timestamp);
            });
            groupAttachment.restore(drafts.get(chatId));
            org.telegram.ox.ui.chat.OxAttachPanel attachmentMenu=new org.telegram.ox.ui.chat.OxAttachPanel(this);
            // F-01：群聊也走「面板占输入法位置」，和单聊一致。
            groupChat.setOnAttach(()->{
                if (groupChat.isPanelOpen()) { groupChat.hidePanel(); return; }
                org.telegram.ox.ui.chat.OxAttachPanel.OnPick picker =
                        new org.telegram.ox.ui.chat.OxAttachPanel.OnPick(){
                    public void onPick(org.telegram.ox.ui.chat.OxAttachPanel.Kind kind){
                        groupChat.hidePanel();
                        groupAttachment.pick(kind);
                    }
                    public void onPickNoFile(String kind){
                        OxDialog.alert(OxGroupPage.this,"这一类还不支持","当前群聊支持图片和普通文件。");
                    }
                };
                attachmentMenu.setOnRequestClose(() -> groupChat.hidePanel());
                groupChat.postDelayed(
                        () -> groupChat.showPanel(attachmentMenu.buildContent(picker)), 150);
            });
            groupChat.setOnMessageAction((action,message)->{
                switch(action){
                    case "copy":MessageActions.copy(this,message.entry);OxDialog.toast(this,"已复制");break;
                    case "reply":case "quote":groupChat.setQuoting(message.entry,null);break;
                    case "label":conversation.edit(entries->org.telegram.ox.OxConversation.toggleStar(entries,message.id));break;
                    case "cancel_send":conversation.cancel(message.id);break;
                    case "retry":OxDialog.confirm(this,"重试未完成的成员","已完成的成员不会重复回答。中断前工具可能已执行，请核对有副作用的操作。","重试",()->conversation.retry(message.id),false);break;
                    case "delete":MessageActions.confirmDelete(this,message.entry,true,new MessageActions.Callback(){
                        public void onChanged(OxChatEntry entry){}public void onDeleted(String id){conversation.delete(message.entry);}public void onReply(OxChatEntry entry){}public void onForward(OxChatEntry entry){}
                    });break;
                }
            });
            OxMaterialScene scene=new OxMaterialScene(this,"chat");scene.addView(groupChat,new android.widget.FrameLayout.LayoutParams(-1,-1));setContentView(scene);
            org.telegram.ox.ui.shell.OxInsets.edgeToEdge(this);org.telegram.ox.ui.shell.OxInsets.applyWithIme(scene);
            renderedVersion=-1;renderedError="";renderConversation(conversation.state());bindConversation();
            OxMaterialScene.styleSystemBars(this,SkinEngine.isDark());return;
        }
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.addView(OxPages.header(this, titleFor(), this::onBack),
                new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, OxRows.dp(this, 52)));

        column = new LinearLayout(this);
        column.setOrientation(LinearLayout.VERTICAL);
        column.setPadding(0, OxRows.dp(this, 8), 0, OxRows.dp(this, 24));
        scroll = new ScrollView(this);
        scroll.setVerticalScrollBarEnabled(false);
        scroll.addView(column, new ScrollView.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        root.addView(scroll, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        setContentView(root);
        OxMaterialScene.styleSystemBars(this, SkinEngine.isDark());
        rebuild();
        bindConversation();
    }

    @NonNull
    private String titleFor() {
        if (chatId == 0) return "群组";
        List<OxAgent> members = OxGroupStore.agents(chatId);
        return groupName() + " · " + members.size() + " 个 Agent";
    }

    /** 群名。没有存名字的（老数据）就叫「群 + id 后四位」。 */
    @NonNull
    private String groupName() {
        if (chatId == 0) return "群组";
        String n = OxGroupStore.groupName(chatId);
        if (n != null && !n.isEmpty()) return n;
        String tail = String.valueOf(Math.abs(chatId));
        return "群 " + (tail.length() > 4 ? tail.substring(tail.length() - 4) : tail);
    }

    private void onBack() {
        if (chatId != 0) {
            rememberDraft();groupChat=null;chatId = 0;
            build();
        } else {
            finish();
        }
    }

    private void rebuild() {
        if (column == null) return;
        if(groupChat!=null){groupChat.setTitle(titleFor());groupChat.onSkinChanged();return;}
        column.removeAllViews();buildList();
    }

    // ══════════════════════════════════════════════════════════
    // 列表
    // ══════════════════════════════════════════════════════════

    private void buildList() {
        List<Long> ids = OxGroupStore.chatIds();

        if (ids.isEmpty()) {
            column.addView(OxRows.empty(this, "还没有群组",
                    "建一个群，把几个 Agent 拉进来。它们会各自回话，"
                            + "不是同一个人换腔调。", null, null), OxRows.lp(this));
        } else {
            column.addView(OxRows.groupTitle(this, "全部群组"), OxRows.lp(this));
            LinearLayout card = OxRows.card(this);
            boolean first = true;
            for (Long id : ids) {
                if (id == null) continue;
                if (!first) card.addView(OxRows.divider(this));
                first = false;
                List<OxAgent> members = OxGroupStore.agents(id);
                StringBuilder who = new StringBuilder();
                for (int i = 0; i < members.size() && i < 3; i++) {
                    if (who.length() > 0) who.append(" · ");
                    who.append(members.get(i).name == null ? members.get(i).id : members.get(i).name);
                }
                if (members.size() > 3) who.append(" …");
                final long target = id;
                // 群组卡片行：本页切换当前会话，不跳新页 → 动作行（无 ›）。
                card.addView(OxRows.actionRow(this,
                        OxGroupStore.groupName(id) == null
                                || OxGroupStore.groupName(id).isEmpty()
                                ? "群 " + id : OxGroupStore.groupName(id),
                        members.isEmpty() ? "空群" : who.toString(),
                        () -> {
                            rememberDraft();groupChat=null;chatId = target;
                            build();
                        }), OxRows.lp(this));
            }
            column.addView(card, OxRows.lp(this));
        }

        column.addView(OxRows.gap(this, OxRows.GROUP_GAP));
        column.addView(OxRows.primaryButton(this, "新建群组", this::createGroup), OxRows.lp(this));
        column.addView(OxRows.gap(this, 12));
        column.addView(OxRows.note(this,
                "群里的对话记录只存在本机。每个 Agent 用自己配的模型与人格，"
                        + "所以同一个问题会看到几种不同的回答 —— 这就是拉多个 Agent 的意义。"),
                OxRows.lp(this));
    }

    private void createGroup() {
        // 第三个参数是「初始文本」不是提示语——原来传 "群名"，输入框里
        // 预填了「群名」两个字，用户不清掉就会建出叫「群名」的群
        // （实测输入框内容 = "群名testgroup"）。
        OxDialog.prompt(this, "新建群组", "", name -> {
            String n = name == null ? "" : name.trim();
            if (n.isEmpty()) {
                OxDialog.toast(this, "群名不能为空");
                return;
            }
            // 负 id：跟 Telegram 群的编码习惯一致（chat 是负的，user 是正的），
            // 这样两套 id 混在一起时不会撞。
            long id = -(1000000000000L + System.currentTimeMillis() % 1000000000L);
            OxGroupStore.setGroupName(id, n);
            OxGroupStore.markLocallyCreated(id);
            OxGroupStore.agents(id); // 建出 prefs 键，让 chatIds() 能列到
            rememberDraft();groupChat=null;chatId = id;
            build();
        });
    }

    private void showMembers(){
        if(membersDialog!=null)membersDialog.dismiss();
        LinearLayout content=new LinearLayout(this);content.setOrientation(LinearLayout.VERTICAL);
        List<OxAgent> members=OxGroupStore.agents(chatId);
        if(members.isEmpty())content.addView(OxRows.note(this,"还没有 Agent，可以拉成员进群。"),OxRows.lp(this));
        for(OxAgent member:members)content.addView(OxRows.actionRow(this,member.name==null?member.id:member.name,modelLabel(member),()->{
            if(membersDialog!=null)membersDialog.dismiss();confirmRemove(member);
        }),OxRows.lp(this));
        content.addView(OxRows.gap(this,16));content.addView(OxRows.primaryButton(this,"拉 Agent 进群",()->{if(membersDialog!=null)membersDialog.dismiss();pickAgentToAdd();}),OxRows.lp(this));
        content.addView(OxRows.gap(this,12));content.addView(OxRows.note(this,"成员按顺序独立作答，同轮看不到其他成员刚刚写出的回复。已经开始的回合使用发送时的成员列表。"),OxRows.lp(this));
        membersDialog=OxDialog.contentDialog(this,"群成员 · "+members.size(),content);
    }

    @NonNull
    private static String modelLabel(@NonNull OxAgent a) {
        if(!org.telegram.ox.OxHarnessAdapter.isLocalApi(a))return org.telegram.ox.OxHarnessAdapter.label(a.harness)
                +(a.harnessModel==null||a.harnessModel.isEmpty()?"":" · "+a.harnessModel);
        if (a.model != null && !a.model.isEmpty()) return a.model;
        if (a.baseUrl != null && !a.baseUrl.isEmpty()) return "已配置接口";
        return "未配置";
    }

    private void confirmRemove(@NonNull OxAgent a) {
        OxDialog.confirm(this, "移出群组",
                "把「" + (a.name == null ? a.id : a.name) + "」移出这个群？对话记录会保留。",
                "移出", () -> {
                    OxGroupStore.removeAgent(chatId, a.id);
                    build();
                });
    }

    private void pickAgentToAdd() {
        List<OxAgent> all = new ArrayList<>();
        List<String> inGroup = OxGroupStore.agentIds(chatId);
        for (OxAgent a : OxAgentStore.listAgents()) {
            if (a == null || a.id == null || a.id.isEmpty()) continue;
            if (inGroup.contains(a.id)) continue;
            all.add(a);
        }
        if (all.isEmpty()) {
            OxDialog.alert(this, "没有可加的 Agent",
                    "这个群里已经有全部 Agent 了。先去「联系人」建一个。");
            return;
        }
        String[] labels = new String[all.size()];
        for (int i = 0; i < all.size(); i++) {
            OxAgent a = all.get(i);
            labels[i] = (a.name == null || a.name.isEmpty() ? a.id : a.name)
                    + (a.isEchoMode() ? "（离线）" : "");
        }
        OxDialog.list(this, labels, which -> {
            OxGroupStore.addAgent(chatId, all.get(which).id);
            build();
        });
    }

    private boolean sendToGroup(@NonNull String text){
        if(conversation==null)return false;
        OxChatEntry user=new OxChatEntry("user",text,System.currentTimeMillis());user.id=groupChat.sendingMessageId();
        OxChatEntry quoted=groupChat==null?null:groupChat.takePendingQuote();
        if(quoted!=null){user.replyToId=quoted.id;user.replyToSender=quoted.sender==null?("user".equals(quoted.role)?"我":"Agent"):quoted.sender;user.replyToText=clip(quoted.content==null?"":quoted.content,200);}
        boolean saved=conversation.enqueue(user);
        if(!saved)OxDialog.toast(this,"未能保存发送记录，正文已保留。");
        return saved;
    }
    private boolean sendGroupAttachment(java.io.File file,String name,String mime,boolean image,String digest,String caption,String messageId,long timestamp){
        if(conversation==null||groupChat==null)return false;
        OxChatEntry user=new OxChatEntry("user",caption,timestamp,image?file.getPath():null);user.id=messageId;
        user.filePath=image?null:file.getPath();user.fileName=name;user.attachmentMime=mime;user.attachmentSha256=digest;user.attachmentBytes=file.length();
        if(!image&&caption.isEmpty())user.content="📎 "+name;
        OxChatEntry quote=groupChat.quotingEntry();if(quote!=null){user.replyToId=quote.id;user.replyToSender=quote.sender==null?("user".equals(quote.role)?"我":"Agent"):quote.sender;user.replyToText=clip(quote.content==null?"":quote.content,200);}
        boolean saved=conversation.enqueue(user);if(saved)groupChat.clearQuote();return saved;
    }
    private void rememberDraft(){if(groupChat!=null){Bundle draft=new Bundle();groupChat.saveDraft(draft);if(groupAttachment!=null)groupAttachment.save(draft);drafts.put(renderedGroupId,draft);}}
    private void disposeAttachment(boolean keep){if(groupAttachment!=null){groupAttachment.dispose(keep);groupAttachment=null;}}
    @Override protected void onActivityResult(int request,int result,android.content.Intent data){super.onActivityResult(request,result,data);if(request==org.telegram.ox.ui.chat.OxAttachmentController.PICK&&groupAttachment!=null)groupAttachment.result(result,data);}
    @Override protected void onPostResume(){super.onPostResume();if(groupAttachment!=null)groupAttachment.resumePreview();}
    private void bindConversation(){
        if(started&&!observing&&conversation!=null&&observer!=null){observing=true;conversation.observe(observer);}
    }
    private void releaseConversation(){
        if(conversation!=null){if(observing&&observer!=null)conversation.detach(observer);conversation.releaseOwner();}
        observing=false;conversation=null;observer=null;dismissPermission();if(membersDialog!=null)membersDialog.dismiss();membersDialog=null;
    }
    private void dismissPermission(){if(permissionDialog!=null)permissionDialog.dismiss();permissionDialog=null;questionId=null;}
    @Override protected void onStart(){super.onStart();started=true;bindConversation();}
    @Override protected void onStop(){rememberDraft();started=false;if(observing&&conversation!=null){conversation.detach(observer);observing=false;}dismissPermission();super.onStop();}
    @Override protected void onDestroy(){
        if(groupAttachment!=null&&!isChangingConfigurations())drafts.remove(renderedGroupId);
        disposeAttachment(isChangingConfigurations());
        if(!isChangingConfigurations())for(Bundle draft:drafts.values())org.telegram.ox.ui.chat.OxAttachmentController.discardSaved(this,draft);
        releaseConversation();super.onDestroy();
    }
    @Override protected void onSaveInstanceState(Bundle out){
        rememberDraft();out.putLong("group.id",chatId);Bundle saved=new Bundle();for(Map.Entry<Long,Bundle> entry:drafts.entrySet())saved.putBundle(entry.getKey().toString(),entry.getValue());out.putBundle("group.drafts",saved);super.onSaveInstanceState(out);
    }
    private void renderConversation(OxChatSession.State state){
        if(groupChat==null||isFinishing()||isDestroyed())return;
        groupChat.setStreamingSender(state.speaker);
        if(renderedVersion!=state.version||!java.util.Objects.equals(renderedError,state.error)){
            List<ChatMessage> messages=new ArrayList<>();
            for(OxChatEntry row:state.entries){
                ChatMessage message=ChatMessage.of(row,"group:"+OxGroupStore.canonicalId(chatId));
                // M4.1：群聊也按设置决定折叠卡默认展开。
                if(message.kind==ChatMessage.Kind.TOOL)message.defaultExpanded=org.telegram.ox.OxMode.isShowTools();
                else if(message.kind==ChatMessage.Kind.WORKING)message.defaultExpanded=org.telegram.ox.OxMode.isShowThinking();
                if("tool".equals(row.kind)&&row.payload!=null)try{org.json.JSONObject payload=new org.json.JSONObject(row.payload);message.flatTitle=payload.optString("t","");message.flatBody=payload.optString("b","");}catch(Exception ignored){}
                messages.add(message);
            }
            if(!state.error.isEmpty()){
                OxChatEntry notice=new OxChatEntry("system",state.error,0);notice.id="group-error:"+state.error;notice.sender="系统";messages.add(ChatMessage.of(notice,"group:"+OxGroupStore.canonicalId(chatId)));
            }
            groupChat.replaceConversation(messages,state.streaming);renderedVersion=state.version;renderedError=state.error;
        }else if(state.streaming.isEmpty())groupChat.clearStreamingText();else groupChat.setStreamingText(state.streaming);
        OxChatSession.Question pending=state.question;
        if(pending==null){dismissPermission();return;}
        if(!started||pending.id.equals(questionId))return;
        dismissPermission();questionId=pending.id;TextView body=new TextView(this);body.setText(pending.agentName+"\n"+pending.name+"("+clip(pending.args,500)+")");body.setTextSize(14);org.telegram.ox.OxTextMetrics.apply(body, org.telegram.ox.OxTextMetrics.DIALOG);body.setTextColor(org.telegram.ox.ui.shell.OxMaterial.foreground(SkinEngine.isDark()));
        permissionDialog=OxDialog.formDialogValidated(this,"允许群成员执行工具？",body,"允许",()->{conversation.decide(pending.id,true);return true;},()->conversation.decide(pending.id,false));
    }

    @NonNull
    private static String clip(@NonNull String s, int max) {
        return s.length() <= max ? s : s.substring(0, max) + "…";
    }
}
