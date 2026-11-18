package org.telegram.ox.ui.chat;

import android.app.Activity;
import android.os.Bundle;
import android.util.Log;
import android.view.ViewGroup;
import android.widget.FrameLayout;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.OxChatEntry;
import org.telegram.ox.OxAgentRuntime;
import org.telegram.ox.OxChatSession;
import org.telegram.ox.OxConversation;
import org.telegram.ox.ui.skin.SkinDocument;
import org.telegram.ox.ui.skin.SkinEngine;

import java.io.InputStream;
import java.util.ArrayList;
import java.util.List;

/**
 * 聊天页验收：真实消息列表 + 1000 条性能测试。
 *
 * <pre>
 * # 普通
 * adb shell am start -n <pkg>/org.telegram.ox.ui.chat.OxChatActivity
 *
 * # 1000 条压测
 * adb shell am start -n <pkg>/org.telegram.ox.ui.chat.OxChatActivity -e count 1000
 * </pre>
 */
public class OxChatActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {

    private static final String TAG = "OxChatPerf";

    /** 默认条数。等于设计稿 3-7 面板里的消息数。 */
    private static final int DEFAULT_COUNT = 0;
    private static final String ASSET = "oxskin/all-skins.json";

    @NonNull private OxChatView chat = null;

    @Nullable private OxChatSession session;
    @Nullable private OxChatSession.Observer sessionObserver;
    @Nullable private android.app.Dialog questionDialog;
    private String shownQuestion,lastSessionError="";
    private long sessionVersion=-1;
    private boolean observing,businessUi=true;

    /** 当前 agent。setupRuntime 里赋值，Sink 回调里读。 */
    @Nullable private org.telegram.ox.OxAgent currentAgent;

    /**
     * 现代材质场景容器（2026-11-12，UI-14）。
     *
     * <p>现代材质模式下屏幕上的颜色全靠它 {@code drawPlane} 画，
     * 底色原来是硬编码的。要让它吃作用域色，得留着引用。
     */
    @Nullable private org.telegram.ox.ui.shell.OxMaterialScene sceneWrap;

    /**
     * 构造消息，带上当前会话的 agent id（2026-11-12，UI-14）。
     *
     * <p>之前所有调用点都是 {@code ChatMessage.of(e, "perf-dialog")}——
     * dialogId 硬编码成 "perf-dialog"，agentId 靠 {@code entry.sender}，
     * 而单聊里 sender 是空的。结果 {@code ScopeKey} 的 agent 层永远是 null，
     * {@code scopes.agent} 匹配不上。
     *
     * <p>现在把 currentAgent.id 传进去，单聊也能命中 agent 作用域。
     */
    @NonNull
    private ChatMessage chatMessage(@NonNull org.telegram.ox.OxChatEntry e) {
        return ChatMessage.of(e, dialogId(),
                currentAgent == null ? null : currentAgent.id);
    }

    /**
     * 当前会话 id（2026-11-12，UI-14）。
     *
     * <p><b>为什么不再硬编码 "perf-dialog"</b>：{@code OxAgentStore} 的存储
     * 结构是 {@code filesDir/oxagents/<id>/chat.json}——<b>一个 agent 一个会话</b>。
     * 所以真实的会话 id 就是 agent id。
     *
     * <p>硬编码 "perf-dialog" 的后果：七层合并链第 5 层
     * （{@code scopes.dialog}）永远匹配不上真实会话，用户给某个会话单独
     * 配的样式永远不生效。
     *
     * <p>没有 agent 时回落到 "perf-dialog"，保持旧行为（演示数据用）。
     */
    /**
     * M4.1：折叠卡默认展开与否，由设置页的「工具调用 / 思考展示」开关决定。
     *
     * <p>两个开关此前只被设置页读、聊天页不消费：无论怎么切，折叠卡都硬编码折叠。
     * 现在统一从这一个入口取，历史加载与 session 状态重建两条路径都用它，
     * 否则后一次 replaceConversation 会用新对象覆盖掉前一次的默认值（实测过）。
     */
    private boolean defaultExpandedFor(@NonNull ChatMessage.Kind kind) {
        if (kind == ChatMessage.Kind.TOOL) return org.telegram.ox.OxMode.isShowTools();
        if (kind == ChatMessage.Kind.WORKING) return org.telegram.ox.OxMode.isShowThinking();
        return false;
    }

    @NonNull
    private String dialogId() {
        return currentAgent == null || currentAgent.id == null
                || currentAgent.id.isEmpty()
                ? "perf-dialog"
                : currentAgent.id;
    }
    @Nullable private android.window.OnBackInvokedCallback systemBack;
    @Nullable private OxAttachPanel attachments;
    @Nullable private OxAttachmentController attachmentDraft;

    private void handleSystemBack(){
        android.view.View decor=getWindow().getDecorView();boolean imeVisible=false;
        if(android.os.Build.VERSION.SDK_INT>=30){
            android.view.WindowInsets insets=decor.getRootWindowInsets();
            imeVisible=insets!=null&&insets.isVisible(android.view.WindowInsets.Type.ime());
        }else{
            android.graphics.Rect visible=new android.graphics.Rect();decor.getWindowVisibleDisplayFrame(visible);
            imeVisible=decor.getHeight()-visible.bottom>getResources().getDisplayMetrics().density*120;
        }
        // 面板开着时先收面板：返回手势不应该直接把聊天页关掉。
        if (chat != null && (chat.isPanelOpen() || chat.isEmojiOpen())) {
            if (chat.isEmojiOpen()) chat.setEmojiOpen(false);
            chat.hidePanel();
            if (attachments != null && attachments.isShowing()) attachments.dismiss();
            return;
        }
        android.view.View focused=getCurrentFocus();
        if(imeVisible){
            if(android.os.Build.VERSION.SDK_INT>=30 && getWindow().getInsetsController()!=null)
                getWindow().getInsetsController().hide(android.view.WindowInsets.Type.ime());
            android.view.inputmethod.InputMethodManager manager=(android.view.inputmethod.InputMethodManager)getSystemService(INPUT_METHOD_SERVICE);
            if(manager!=null)manager.hideSoftInputFromWindow(decor.getWindowToken(),0);
            if(focused!=null)focused.clearFocus();
            chat.setFocusableInTouchMode(true);chat.requestFocus();return;
        }
        finish();
    }
    @Override public void onBackPressed(){handleSystemBack();}
    @Override protected boolean handlesBackItself(){return true;}
    /** M3.5：同一个 Agent 改名后，顶栏标题就地更新。 */
    private final org.telegram.ox.OxIdentityEvents.Listener identityListener = change -> {
        if (change.agentId == null) return;
        final org.telegram.ox.OxAgent agent = currentAgent;
        if (agent == null || !change.agentId.equals(agent.id)) return;
        final String name = change.name;
        runOnUiThread(() -> {
            if (isFinishing() || isDestroyed() || chat == null) return;
            chat.setTitle(name.trim().isEmpty() ? "对话" : name);
        });
    };

    @Override protected void onDestroy(){
        org.telegram.ox.OxIdentityEvents.removeListener(identityListener);
        if(android.os.Build.VERSION.SDK_INT>=33 && systemBack!=null)getOnBackInvokedDispatcher().unregisterOnBackInvokedCallback(systemBack);
        if(attachments!=null)attachments.dispose();
        if(attachmentDraft!=null)attachmentDraft.dispose(isChangingConfigurations());
        if(session!=null)session.releaseOwner();
        super.onDestroy();
    }

    @Override protected void onResume() {
        super.onResume();
        if (chat != null) chat.onSkinChanged();
    }

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        if(savedInstanceState!=null && savedInstanceState.containsKey("ox.chat.agent"))
            getIntent().putExtra("agent_id",savedInstanceState.getString("ox.chat.agent"));
        if(android.os.Build.VERSION.SDK_INT>=33){systemBack=this::handleSystemBack;
            // Own the input-overlay dismissal before the IME's callback, so one
            // Back has one owner on both platform and vendor input methods.
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_OVERLAY,systemBack);}

        // 调试用：--ei overlay 1 切到半透明模糊，0 是边缘渐隐。
        // 后面接进微调页后，这个入口保留给验收。
        int overlay = getIntent().getIntExtra("overlay", -1);
        if (overlay >= 0) {
            org.telegram.ox.ui.chat.OxChatSpec.overlayForm = overlay;
        }
        int composer = getIntent().getIntExtra("composer", -1);
        if (composer >= 0) {
            org.telegram.ox.ui.chat.OxChatSpec.composerForm = composer;
        }
        // 2026-11-12（UI-14）：消息形态从偏好读，intent 可覆盖（验收用）。
        int bubble = getIntent().getIntExtra("bubble", -1);
        org.telegram.ox.ui.chat.OxChatSpec.bubbleForm =
                bubble >= 0 ? bubble : org.telegram.ox.OxMode.getBubbleForm();

        loadSkinIfNeeded();
        applyBarColors();
        org.telegram.ox.OxIdentityEvents.addListener(identityListener);

        chat = new OxChatView(this);
        chat.restoreDraft(savedInstanceState);
        chat.setTitle("对话");
        chat.setJumpLabel(null, null);

        // adb -e count 1000 传的是字符串，getIntExtra 读不到，两种都试
        int count = DEFAULT_COUNT;
        try {
            count = getIntent().getIntExtra("count", DEFAULT_COUNT);
        } catch (Throwable t) {
        org.telegram.ox.OxLog.w("OxChatActivity", "操作失败", t);
        }
        if (count == DEFAULT_COUNT) {
            String raw = getIntent().getStringExtra("count");
            if (raw != null) {
                try {
                    count = Integer.parseInt(raw.trim());
                } catch (NumberFormatException ignored) {
                }
            }
        }
        chat.adapter().setDialogId(dialogId());

        // -e mode 33 走 3-3 布局（头像独立成列），默认 3-7
        String mode = getIntent().getStringExtra("mode");
        if ("33".equals(mode)) {
            chat.adapter().setAvatarInColumn(true);
            chat.setJumpLabel(null, null);
        } else if ("34".equals(mode)) {
            chat.adapter().setPlainMode(true);
            chat.setJumpLabel(null, null);
        } else if ("35".equals(mode)) {
            chat.adapter().setPlainMode(true);
        }

        // 先解析 agent，再建消息列表：loadHistory 要用 currentAgent.id。
        businessUi=count==DEFAULT_COUNT;
        setupRuntime();

        // F-04：把 agent 名字注入 ChatMessage，入向气泡用它当发送者名。
        // 必须在 setupRuntime 之后（currentAgent 在那里才解析出来），
        // 且要在 loadHistory 之前——否则首次打开还是显示 "Agent"。
        if (currentAgent != null) {
            ChatMessage.setInboundName(currentAgent.name);
        }

        // 2026-11-12（UI-14）：把会话级作用域交给 chat 视图。
        //
        // 之前 OxChatView 里所有 SkinEngine.resolve(...) 都传 null（= GLOBAL），
        // 所以用户给某个 agent 单独配的页面底色 / 顶栏 / 输入区样式在聊天页上
        // 完全看不到——scopes.agent 那条链路是死的。
        //
        // 现在按当前 agent 建一个 ScopeKey，页面级解析都吃它。
        // 必须在 setupRuntime 之后（currentAgent 在那里才解析出来）。
        chat.setScope(currentAgent == null
                ? org.telegram.ox.ui.skin.ScopeKey.GLOBAL
                : org.telegram.ox.ui.skin.ScopeKey.ofAgent(dialogId(), currentAgent.id));

        // 现代材质模式下屏幕颜色是 OxMaterialScene.drawPlane 画的，
        // 底色硬编码。把作用域色也传给它，否则聊天页看不到作用域效果。
        // 磁盘草稿优先于 Bundle（D02）。
        //
        // Bundle 只在配置变更/进程被杀时有效；用户按返回退出 Activity
        // 再进来时 Bundle 是空的。原来草稿只在 Bundle 里，所以退出就丢。
        // 磁盘按 agent id 存，退出再进来能接着打。
        //
        // 必须放在 setupRuntime 之后：currentAgent 在那里才解析出来，
        // 早于它读草稿会拿到 null id（第一次接在这里就是这么错的）。
        if (currentAgent != null) {
            String saved = org.telegram.ox.OxDrafts.load(this, currentAgent.id);
            if (saved != null && !saved.isEmpty()) chat.setDraftText(saved);
        }
        // 外部带进来的草稿（L04「请 Agent 回信」）。
        //
        // 优先级高于本地草稿：用户从信件页点「请 Agent 回信」是明确
        // 要发这封信的内容，被上次没发完的旧草稿盖掉就错了。
        if (getIntent() != null) {
            String incoming = getIntent().getStringExtra("draft");
            if (incoming != null && !incoming.trim().isEmpty()) {
                chat.setDraftText(incoming);
                // 用掉就清掉，避免旋转屏幕后又盖回来。
                getIntent().removeExtra("draft");
            }
        }

        long t0 = System.currentTimeMillis();
        List<ChatMessage> msgs = buildMessages(count);
        long t1 = System.currentTimeMillis();
        chat.adapter().submit(msgs);
        long t2 = System.currentTimeMillis();

        Log.i(TAG, "造 " + count + " 条: " + (t1 - t0) + " ms, submit: " + (t2 - t1) + " ms");

        chat.setOnSend(text -> {
            if(session==null)return false;
            OxChatEntry entry=new OxChatEntry("user",text,System.currentTimeMillis());
            entry.id=chat.sendingMessageId();
            quote(entry,chat.takePendingQuote());
            return session.enqueue(entry);
        });

        chat.setOnBack(this::finish);
        attachments=new OxAttachPanel(this);
        attachmentDraft=new OxAttachmentController(this,chat,currentAgent.id,this::acceptAttachment);
        // F-03：有附件时点发送，附件和文字一起提交。
        // 附件条由 acceptAttachment 成功后清掉（见该方法）。
        chat.setOnSendAttachment(text -> {
            if (!attachmentDraft.hasReady()) {
                org.telegram.ox.ui.component.OxDialog.alert(this, "附件还没读完", "稍等一下，或者点 × 重新选择。");
                return false;
            }
            return attachmentDraft.commit(text);
        });
        if(savedInstanceState!=null)attachmentDraft.restore(savedInstanceState);
        // M4.9：移除聊天界面常驻的 ADB/Shizuku 技术状态胶囊（诊断保留在权限与设置页，不占用对话阅读区）
        chat.setPermissionEntries(null);
        chat.setOnBeforeEmoji(() -> { if (attachments.isShowing()) attachments.dismiss(); });
        chat.setOnAttach(() -> {
            // F-01：附件面板占输入法位置，不再是浮在输入框上方的卡片。
            //
            // 微信/Telegram 的做法：点「+」→ 收键盘 → 输入胶囊上移 →
            // 面板占住原来输入法的位置。这里用 OxChatView.showPanel()，
            // 高度由 WindowInsetsAnimationCompat 测到的 IME 高度决定。
            if (chat.isEmojiOpen()) chat.setEmojiOpen(false);
            if (chat.isPanelOpen()) { chat.hidePanel(); return; }
            // 先收键盘——面板和输入法互斥。
            hideImeForPanel();
            OxAttachPanel.OnPick picker = new OxAttachPanel.OnPick() {
                @Override public void onPick(@NonNull OxAttachPanel.Kind kind) {
                    chat.hidePanel();
                    attachmentDraft.pick(kind);
                }
                @Override public void onPickNoFile(@NonNull String kind) {
                    org.telegram.ox.ui.component.OxDialog.alert(OxChatActivity.this,
                            "这一类还不支持",
                            "视频、音乐、语音、位置与联系人暂不支持发送。可以选择图片或普通文件。");
                }
            };
            attachments.setOnRequestClose(() -> chat.hidePanel());
            // 等键盘收完再展开，否则面板按「键盘还占着」的尺寸算位置。
            chat.postDelayed(() -> chat.showPanel(attachments.buildContent(picker)), 150);
        });

        // 长按菜单的动作。原来回调没人接，点「复制」「删除」什么都不发生。
        //
        // 五个动作里：
        //   copy   → MessageActions.copy（真的写剪贴板）
        //   delete → MessageActions.confirmDelete（确认后从 chat.json 删掉）
        //   reply / quote → 把引用挂到输入框，下一条消息带着它发出去
        //   label  → 现在只是给消息打 tags，先提示「已标记」并把 tags 写进条目
        // F-04：点助手名 → 弹改昵称的输入框（OxDialog.editText，和「编辑消息」
        // 用同一个组件，视觉一致）。改完写回 agent 并刷新消息列表的发送者名。
        chat.setOnNameClick((msg, anchor) -> {
            if (currentAgent == null) return;
            android.widget.EditText input = new android.widget.EditText(this);
            input.setText(currentAgent.name);
            input.setSingleLine(true);
            input.setSelection(input.getText().length());
            org.telegram.ox.ui.component.OxDialog.editText(this,
                    "\u4fee\u6539\u540d\u5b57", input, "\u4fdd\u5b58",
                    text -> {
                        String next = text.trim();
                        if (next.isEmpty() || next.equals(currentAgent.name)) return;
                        currentAgent.name = next;
                        org.telegram.ox.OxAgentStore.saveAgent(currentAgent);
                        // F-04：把新名字注入 ChatMessage，再重绘——否则
                        // 历史气泡上的旧名字不会变（sender() 原来写死 "Agent"）。
                        ChatMessage.setInboundName(next);
                        chat.reloadNames();
                    });
        });

        chat.setOnMessageAction((action, msg) -> {
            if (currentAgent == null) return;
            switch (action) {
                case "retry":
                    if(session!=null)org.telegram.ox.ui.component.OxDialog.confirm(this,"重试发送",
                            "将继续这条消息，已保存的工具结果会保留。中断前的工具可能已执行；不要重复有副作用的操作。",
                            "重试",()->session.retry(OxConversation.id(msg.entry)),false);
                    break;
                case "cancel_send":
                    if(session!=null)session.cancel(OxConversation.id(msg.entry));
                    break;
                case "copy":
                    org.telegram.ox.ui.chat.MessageActions.copy(this, msg.entry);
                    org.telegram.ox.ui.component.OxDialog.toast(this, "已复制");
                    break;
                case "delete":
                    org.telegram.ox.ui.chat.MessageActions.confirmDelete(
                            this, msg.entry, true,
                            new org.telegram.ox.ui.chat.MessageActions.Callback() {
                        @Override public void onChanged(@NonNull OxChatEntry entry) { }
                        @Override public void onDeleted(@NonNull String id) {
                            deleteEntry(msg.entry);
                        }
                        @Override public void onReply(@NonNull OxChatEntry entry) { }
                        @Override public void onForward(@NonNull OxChatEntry entry) { }
                    });
                    break;
                case "reply":
                case "quote":
                    chat.setQuoting(msg.entry, () -> {
                        if (currentAgent == null) return;
                        String name = "assistant".equals(msg.entry.role)
                                ? (currentAgent.name == null ? "对方" : currentAgent.name)
                                : "我";
                        org.telegram.ox.ui.component.OxDialog.toast(this,
                                "正在回复「" + name + "」的那条消息");
                    });
                    break;
                case "label":
                    toggleTag(msg.entry);
                    break;
                case "guard_false_positive": {
                    // 事件按「本轮用户请求 id」记录，助手行的 turn_id 在群聊里是
                    // 成员任务 id，所以优先用 payload 里的 turn_id 回查。
                    String tid = guardTurnId(msg.entry);
                    boolean ok = currentAgent != null
                            && org.telegram.ox.guard.OxOutputEventStore.reportFalsePositive(
                                    currentAgent.id, tid);
                    org.telegram.ox.ui.component.OxDialog.toast(this,
                            ok ? "已标记为误报，可在「设置 → 对话 → 输出控制」调整该规则"
                               : "已记录误报反馈");
                    break;
                }
                case "guard_view_raw":
                    org.telegram.ox.ui.component.OxDialog.alert(this,
                            "被拦截的原文（本机保存，未发送）",
                            guardRawText(msg.entry));
                    break;
                case "style_one":
                    // 2026-11-12（UI-14）：第 7 层——只改这一条消息的样式。
                    showInstanceStylePicker(msg);
                    break;
                default:
                    break;
            }
        });

        // 顶栏更多 → 直接进 Agent 资料页（webui 定稿的那一页，带拉黑控件）。
        // 原来弹底部面板再选一次，多一步；用户要的是点更多就到资料页。
        chat.setOnMore(() -> {
            if(currentAgent==null){org.telegram.ox.ui.component.OxDialog.toast(this,"没有可用的 Agent");return;}
            android.content.Intent i = new android.content.Intent(this,
                    org.telegram.ox.ui.agents.OxAgentsActivity.class);
            i.putExtra(org.telegram.ox.ui.agents.OxAgentsActivity.EXTRA_PROFILE,
                    currentAgent.id);
            startActivity(i);
        });

        org.telegram.ox.ui.shell.OxMaterialScene scene =
                new org.telegram.ox.ui.shell.OxMaterialScene(this, "chat");
        sceneWrap = scene;
        FrameLayout wrap = scene;
        wrap.addView(chat, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        setContentView(wrap);

        // 2026-11-12（UI-14）：作用域色必须在 setContentView 之后设。
        //
        // 踩过的坑：第一版放在 setupRuntime() 后面，那时 sceneWrap 还是 null
        // （它在 setContentView 这段才赋值），日志显示 sceneWrap=false，
        // 颜色算对了但没传进去。
        sceneWrap.setScopeBackground(scopedPageBackground());

        // 统一页面切换动画（M3 forward/backward）
        org.telegram.ox.ui.motion.OxMotion.applyPageTransition(this);
        // 状态栏留白。用系统给的真实高度，不写死 48dp。
        org.telegram.ox.ui.shell.OxInsets.edgeToEdge(this);
        // 用 applyWithIme：键盘弹起时底部留白跟着长，悬浮输入区才会上浮。
        org.telegram.ox.ui.shell.OxInsets.applyWithIme(wrap);
        // 页面进场：淡入 + 从右侧 16dp 滑入。
        org.telegram.ox.ui.motion.OxMotion.fadeSlideInX(wrap, org.telegram.ox.ui.motion.OxMotion.PAGE_ENTER_DX);
        // 状态栏底色 + 图标颜色，两个都要设。
        // 只设图标颜色的话，底色留系统默认白，深色皮肤下状态栏是一条白条。
        applyBarColors();
        applyLightSystemBars();

        // 设计稿 3-7 是从顶部开始的长会话视图，不滚到底
        // 压测模式才滚到底
        if (count != DEFAULT_COUNT) chat.scrollToBottom();
    }

    /**
     * 读当前 agent 的历史对话，转成列表模型。
     *
     * <p>这是聊天页的唯一数据来源：进入页面时读，每次追加时写。
     * 读不到 agent 或文件不存在时返回空表，页面就是空状态。
     */
    @NonNull
    /**
     * 第 7 层入口：只改这一条消息的样式（2026-11-12，UI-14）。
     *
     * <p>七层合并链最高层是 {@code instances.message}。写入 API
     * （{@link org.telegram.ox.ui.skin.SkinDocument#putInstanceScope}）
     * 早就有了，但没有任何 UI 入口——用户想「只把这一条气泡改个色」做不到。
     *
     * <p>这里给一个最小可用的入口：选几个常用属性（气泡底色 / 文字色 /
     * 圆角），写进 {@code instances.message.<messageId>.components}。
     * 只影响这一条，别的消息和全局都不动。
     */
    private void showInstanceStylePicker(@NonNull ChatMessage msg) {
        // 用真实被读取的组件，不是凭空造的。
        //
        // 踩过的坑：第一版写 "bubble.in"，但 MessageRow 里根本没有气泡背景
        // ——3-7 布局是竖线 + 头像 + 文字，没有气泡底。写了没人读。
        //
        // 实际被 resolve 的是这两个：
        //   page.foreground   → 正文文字色（reapplyStyle 里 body.setTextColor）
        //   avatar.background → 头像底色
        //   avatar.radius     → 头像圆角
        String[] labels = {
                "\u6587\u5b57\u8272\uff1a\u6df1\u58a8",
                "\u6587\u5b57\u8272\uff1a\u6731\u7ea2",
                "\u6587\u5b57\u8272\uff1a\u5b9d\u84dd",
                "\u5934\u50cf\u5e95\u8272\uff1a\u6696\u9ec4",
                "\u5934\u50cf\u5706\u89d2\uff1a4dp",
                "\u6e05\u9664\u8fd9\u4e00\u6761\u7684\u8986\u76d6"
        };
        org.telegram.ox.ui.component.OxDialog.list(this, labels, idx -> {
            try {
                org.json.JSONObject comp = new org.json.JSONObject();
                switch (idx) {
                    case 0: comp.put("page", tint("#0A251F")); break;
                    case 1: comp.put("page", tint("#A32B22")); break;
                    case 2: comp.put("page", tint("#1B4F9C")); break;
                    case 3: comp.put("avatar", tint("#FFF3D6")); break;
                    case 4: comp.put("avatar", radius(4)); break;
                    default:
                        // 清除：传 null 会删掉这一层
                        saveInstanceScopeOverride(msg.id, null);
                        return;
                }
                saveInstanceScopeOverride(msg.id, comp);
            } catch (Throwable t) {
                org.telegram.ox.ui.component.OxDialog.toast(this,
                        "\u5199\u5165\u5931\u8d25\uff1a" + t.getMessage());
            }
        });
    }

    /**
     * 拼一个只有颜色的组件覆盖。
     *
     * <p>page 用 {@code foreground}（正文色），avatar 用 {@code background}
     * （头像底色）。两个都写，多余的键在合并时会被忽略，不会出错。
     */
    @NonNull
    private static org.json.JSONObject tint(@NonNull String hex) {
        org.json.JSONObject o = new org.json.JSONObject();
        try {
            o.put("foreground", hex);
            o.put("background", hex);
        } catch (Throwable ignored) { }
        return o;
    }

    /** 拼一个只有圆角的组件覆盖。 */
    @NonNull
    private static org.json.JSONObject radius(int dp) {
        org.json.JSONObject o = new org.json.JSONObject();
        try {
            o.put("radius", dp + "dp");
        } catch (Throwable ignored) { }
        return o;
    }

    /**
     * 把覆盖写进 {@code instances.message.<messageId>}（2026-11-12，UI-14）。
     *
     * @param components null 或空 = 删掉这一条的覆盖
     */
    private void saveInstanceScopeOverride(@NonNull String messageId,
            @Nullable org.json.JSONObject components) {
        try {
            org.telegram.ox.ui.skin.SkinDocument doc =
                    org.telegram.ox.ui.skin.SkinEngine.document();
            if (doc == null) {
                org.telegram.ox.ui.component.OxDialog.toast(this,
                        "\u6ca1\u6709\u53ef\u7528\u7684\u76ae\u80a4");
                return;
            }
            org.json.JSONObject merged = null;
            if (components != null && components.length() > 0) {
                org.json.JSONObject existing = doc.instanceScope(messageId);
                merged = existing == null
                        ? new org.json.JSONObject()
                        : new org.json.JSONObject(existing.toString());
                java.util.Iterator<String> it = components.keys();
                while (it.hasNext()) {
                    String k = it.next();
                    org.json.JSONObject cur = merged.optJSONObject(k);
                    org.json.JSONObject add = components.optJSONObject(k);
                    if (cur != null && add != null) {
                        java.util.Iterator<String> it2 = add.keys();
                        while (it2.hasNext()) {
                            String k2 = it2.next();
                            cur.put(k2, add.opt(k2));
                        }
                    } else if (add != null) {
                        merged.put(k, new org.json.JSONObject(add.toString()));
                    }
                }
            }
            doc.putInstanceScope(messageId, merged);

            org.telegram.ox.ui.skin.SkinStore store =
                    new org.telegram.ox.ui.skin.SkinStore(getFilesDir());
            boolean ok = store.saveCurrent(doc);
            if (ok) {
                // 必须重设文档，SkinEngine 的样式缓存才会清。
                // 只 saveCurrent 不清缓存的话，resolve 命中旧值，
                // 界面上看不到任何变化。
                org.telegram.ox.ui.skin.SkinEngine.setDocument(
                        doc, doc.tokens, doc.isDark());
                chat.adapter().notifyDataSetChanged();
            }
            org.telegram.ox.ui.component.OxDialog.toast(this,
                    ok ? "\u5df2\u4fdd\u5b58\u5230\u8fd9\u4e00\u6761"
                       : "\u4fdd\u5b58\u5931\u8d25");
        } catch (Throwable t) {
            org.telegram.ox.ui.component.OxDialog.toast(this,
                    "\u4fdd\u5b58\u5931\u8d25\uff1a" + t.getMessage());
        }
    }


    private List<ChatMessage> loadHistory() {
        if (currentAgent == null || currentAgent.id == null || currentAgent.id.isEmpty()) {
            return new ArrayList<>();
        }
        List<OxChatEntry> entries;
        try {
            entries = OxConversation.visible(org.telegram.ox.OxAgentStore.loadChat(currentAgent.id),System.currentTimeMillis());
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxChatActivity", "读聊天记录失败", t);
            return new ArrayList<>();
        }
        List<ChatMessage> out = new ArrayList<>(entries.size());
        for (OxChatEntry e : entries) {
            ChatMessage m = chatMessage(e);
            if (m.kind == ChatMessage.Kind.TOOL) {
                // 折叠卡：从 payload 还原工具名和输出。
                // 老记录（payload 为空）仍按扁平行显示，只是展开体是空的。
                String[] flat = parseFlatPayload(e.payload);
                m.flatTitle = flat == null ? null : flat[0];
                m.flatBody = flat == null ? null : flat[1];
                // M4.1：这两个开关此前只被设置页读、聊天页不消费，等于空转。
                // 「工具调用」开 = 新到的工具折叠卡默认展开；关 = 默认折叠（仍可点开）。
                m.defaultExpanded = defaultExpandedFor(m.kind);
            } else if (m.kind == ChatMessage.Kind.WORKING) {
                m.defaultExpanded = defaultExpandedFor(m.kind);
            }
            out.add(m);
        }
        // P7 接线：按内存窗口裁剪。
        //
        // 为什么需要这一步：v4 P7 写了 OxMessageVirtualizer
        // （分页 30-50 / 内存窗口 150-200 / 折叠 / 流式只更新最后一条），
        // 但一处都没被调用。loadHistory 返回全量——几百条的老会话
        // 全进 RecyclerView，内存吃不住。
        //
        // 只保留最近 MEMORY_WINDOW（180）条。更早的历史仍在
        // ox_chat_dialogs 里，只是不一次全加载。
        //
        // 裁剪失败用全量——接线不会把历史搞没。
        try {
            int window = org.telegram.ox.perf.OxMessageVirtualizer.MEMORY_WINDOW;
            if (out.size() > window) {
                int drop = out.size() - window;
                List<ChatMessage> trimmed = new ArrayList<>(out.subList(drop, out.size()));
                org.telegram.ox.OxLog.i("OxChatActivity",
                        "history trimmed: " + out.size() + " -> " + trimmed.size()
                                + " (released " + drop + ")");
                return trimmed;
            }
        } catch (Throwable ignored) {
            // 裁剪失败用全量
        }
        return out;
    }

    /**
     * 造消息。
     *
     * <p>默认造设计稿 3-7 面板里那份对话，逐字一致，时间也一致。
     * 传 {@code count} 时改造成压测数据。
     */
    @NonNull
    private List<ChatMessage> buildMessages(int count) {
        // Fixtures are explicit debug probes, never the user's initial conversation.
        boolean probe = org.telegram.ox.BuildConfig.DEBUG
                && (getIntent().hasExtra("count") || getIntent().hasExtra("mode"));
        if (!probe) return loadHistory();
        count = Math.max(0, Math.min(count, 2000));
        // 3-3 模式：只有两条消息，和设计稿 3-3 一致
        String m = getIntent().getStringExtra("mode");
        if ("33".equals(m)) return twoMessages();
        if ("34".equals(m)) return twoMessages();
        if ("35".equals(m)) return fourMessages();
        if (count == 13) return designMessages();

        List<ChatMessage> out = new ArrayList<>(count);
        long base = System.currentTimeMillis() - count * 60_000L;

        for (int i = 0; i < count; i++) {
            long ts = base + i * 60_000L;
            int mod = i % 7;

            String role;
            String content;
            String sender = null;

            if (mod == 0) {
                role = "user";
                content = "\u8fd9\u662f\u7b2c " + (i + 1) + " \u6761\u7528\u6237\u6d88\u606f\uff0c"
                        + "\u7528\u6765\u68c0\u67e5\u51fa\u5411\u6c14\u6ce1\u7684\u5bbd\u5ea6\u3001"
                        + "\u5706\u89d2\u548c\u6587\u5b57\u989c\u8272\u662f\u5426\u6b63\u786e\u3002";
            } else if (mod == 1) {
                role = "assistant";
                sender = "Puppy";
                content = "\u8fd9\u662f\u7b2c " + (i + 1) + " \u6761 Agent \u56de\u590d\u3002";
            } else if (mod == 2) {
                role = "assistant";
                sender = "Puppy";
                content = "\u2713 tool_calling 1.2s \u00b7 4.8 KB";
            } else if (mod == 3) {
                role = "assistant";
                sender = "Puppy";
                content = "thinking 2.4s";
            } else if (mod == 4) {
                role = "user";
                content = "\u77ed\u6d88\u606f " + (i + 1);
            } else if (mod == 5) {
                role = "assistant";
                sender = "Puppy";
                content = "\u8fd9\u662f\u4e00\u6761\u6bd4\u8f83\u957f\u7684\u56de\u590d\uff0c"
                        + "\u7528\u6765\u6d4b\u8bd5\u6c14\u6ce1\u7684\u6700\u5927\u5bbd\u5ea6\u9650\u5236\u3002"
                        + "\u5f53\u6587\u5b57\u8d85\u8fc7\u5c4f\u5e55\u5bbd\u5ea6\u65f6\u5e94\u8be5"
                        + "\u81ea\u52a8\u6362\u884c\u3002";
            } else {
                role = "assistant";
                sender = "Puppy";
                content = "\u7b2c " + (i + 1) + " \u6761";
            }

            OxChatEntry e = new OxChatEntry(role, content, ts);
            e.sender = sender;
            out.add(chatMessage(e));
        }
        return out;
    }

    /**
     * 设计稿 3-7 面板里那份对话，逐字一致。
     *
     * <p>序列和设计稿完全对应：
     * <pre>
     *   09:02  栖栖   早。今天想先做哪块？
     *   09:03  我     先把 OxUI 的顶栏改完。
     *         栖栖   thinking 2.4s（收起）
     *   09:05  栖栖   好，我把返回、标题、更多先摆好。
     *   09:12  我     构建又失败了，看下日志。
     *         栖栖   ✓ tool_calling 1.2s · 4.8 KB（收起）
     *         栖栖   ✗ tool_calling 38.4s · 退出码 1（收起）
     *         栖栖   thinking 2.4s（展开，带推理正文）
     *   09:15  栖栖   是 google-services.json 缺失。我加了个空占位。
     *   09:20  我     好。顺便把配色也定了吧。
     *         栖栖   ✓ tool_calling 0.8s · 2.1 KB（展开，带标题和代码）
     *   09:22  栖栖   配色我建议先用青墨这一套。
     *   09:25  我     嗯，先这样。
     * </pre>
     */
    @NonNull
    private List<ChatMessage> designMessages() {
        List<ChatMessage> out = new ArrayList<>(13);
        // 2026-11-02 09:02:00 +08:00
        long t = 1793581320000L;

        out.add(msg("assistant", "Puppy",
                "\u65e9\u3002\u4eca\u5929\u60f3\u5148\u505a\u54ea\u5757\uff1f", t));
        out.add(msg("user", null,
                "\u5148\u628a OxUI \u7684\u9876\u680f\u6539\u5b8c\u3002", t + 60_000L));
        out.add(msg("assistant", "Puppy", "thinking 2.4s", t + 120_000L));
        out.add(msg("assistant", "Puppy",
                "\u597d\uff0c\u6211\u628a\u8fd4\u56de\u3001\u6807\u9898\u3001"
                        + "\u66f4\u591a\u5148\u6446\u597d\u3002", t + 180_000L));
        out.add(msg("user", null,
                "\u6784\u5efa\u53c8\u5931\u8d25\u4e86\uff0c\u770b\u4e0b\u65e5\u5fd7\u3002",
                t + 600_000L));
        out.add(msg("assistant", "Puppy",
                "\u2713 tool_calling 1.2s \u00b7 4.8 KB", t + 660_000L));
        out.add(msg("assistant", "Puppy",
                "\u2717 tool_calling 38.4s \u00b7 \u9000\u51fa\u7801 1", t + 720_000L));
        out.add(msg("assistant", "Puppy", "thinking 2.4s", t + 780_000L)
                .flat(null,
                        "\u65e5\u5fd7\u91cc\u662f google-services.json \u7f3a\u5931\u3002"
                                + "\u8fd9\u4e2a\u6587\u4ef6\u4e00\u76f4\u5728 .gitignore \u91cc\uff0c"
                                + "\u6240\u4ee5\u6bcf\u6b21 clean \u90fd\u4f1a\u4e22\u3002",
                        null, true));
        out.add(msg("assistant", "Puppy",
                "\u662f google-services.json \u7f3a\u5931\u3002"
                        + "\u6211\u52a0\u4e86\u4e2a\u7a7a\u5360\u4f4d\u3002", t + 780_000L));
        out.add(msg("user", null,
                "\u597d\u3002\u987a\u4fbf\u628a\u914d\u8272\u4e5f\u5b9a\u4e86\u5427\u3002",
                t + 1080_000L));
        out.add(msg("assistant", "Puppy",
                "\u2713 tool_calling 0.8s \u00b7 2.1 KB", t + 1140_000L)
                .flat("\u5df2\u8bfb\u53d6\u914d\u8272\u6587\u4ef6", null,
                        "> Task :TMessagesProj:compileAfatDebug FAILED\n"
                                + "> Caused by: FileNotFoundException",
                        true));
        out.add(msg("assistant", "Puppy",
                "\u914d\u8272\u6211\u5efa\u8bae\u5148\u7528\u9752\u58a8\u8fd9\u4e00\u5957\u3002",
                t + 1200_000L));
        out.add(msg("user", null,
                "\u55ef\uff0c\u5148\u8fd9\u6837\u3002", t + 1380_000L));

        return out;
    }

    /**
     * 设计稿 3-3 的两条消息。
     *
     * <p>一条入向、一条出向，用来验证头像在两侧的摆法。
     */
    @NonNull
    private List<ChatMessage> twoMessages() {
        List<ChatMessage> out = new ArrayList<>(2);
        long t = 1793583480000L;   // 2026-11-02 09:38

        out.add(msg("assistant", "Puppy",
                "\u5e2e\u6211\u770b\u4e0b\u8fd9\u4e2a\u6784\u5efa"
                        + "\u4e3a\u4ec0\u4e48\u5931\u8d25\u3002", t));
        out.add(msg("user", null,
                "\u662f\u53d8\u4f53\u914d\u7f6e\u3002`App` \u53d8\u4f53\u7f3a "
                        + "google-services.json\u3002", t + 180_000L));   // 09:41
        return out;
    }

    /**
     * 设计稿 3-5 的四条消息。
     *
     * <p>比 3-3 多两条，用来把列表撑长，好让回底胶囊浮出来。
     */
    @NonNull
    private List<ChatMessage> fourMessages() {
        List<ChatMessage> out = new ArrayList<>(4);
        long t = 1793578320000L;   // 2026-11-02 08:12

        out.add(msg("assistant", "Puppy",
                "\u65e9\u4e0a\u7684\u6d88\u606f\u2026", t));
        out.add(msg("assistant", "Puppy",
                "\u5e2e\u6211\u770b\u4e0b\u8fd9\u4e2a\u6784\u5efa"
                        + "\u4e3a\u4ec0\u4e48\u5931\u8d25\u3002", t + 5160_000L));
        out.add(msg("user", null,
                "\u662f\u53d8\u4f53\u914d\u7f6e\u3002`App` \u53d8\u4f53\u7f3a "
                        + "google-services.json\u3002", t + 5340_000L));
        out.add(msg("assistant", "Puppy",
                "\u597d\uff0c\u90a3\u518d\u8dd1\u4e00\u6b21\u770b\u770b\u3002",
                t + 5580_000L));
        return out;
    }

    @NonNull
    private static ChatMessage msg(@NonNull String role, @Nullable String sender,
                                   @NonNull String content, long ts) {
        OxChatEntry e = new OxChatEntry(role, content, ts);
        e.sender = sender;
        // 这是 static 的演示数据构造器，拿不到 currentAgent。
        // sender 已经显式给了，直接用它当 agent 作用域。
        return ChatMessage.of(e, "perf-dialog", sender);
    }

    /**
     * 建运行时。三种接入由 OxAgentRuntime 按 agent.harness 分流。
     *
     * <p>agent 从 OxAgentStore 读第一个；读不到就用一个内存里的默认 agent，
     * 这样界面至少能跑起来并显示「未配置」的明确提示。
     */
    /**
     * 换模型（LB20）。
     *
     * <p>从后端真实拉列表——不写死候选。拉不到就如实报错，不列假选项。
     * 选中后写回 agent 配置并让胶囊 morphTo 过渡。
     */
    private void pickModel(@NonNull org.telegram.ox.OxAgent agent) {
        org.telegram.ox.OxModelHub.fetchModels(agent, (ids, error) -> {
            if (error != null || ids.isEmpty()) {
                org.telegram.ox.ui.component.OxDialog.alert(this, "获取模型失败",
                        error == null ? "后端没有返回模型" : error);
                return;
            }
            String[] labels = ids.toArray(new String[0]);
            String curModel = agent.effectiveModel();
            boolean darkSheet = SkinEngine.isDark();
            org.telegram.ox.ui.component.OxDialog.Item[] items =
                    new org.telegram.ox.ui.component.OxDialog.Item[labels.length];
            for (int i = 0; i < labels.length; i++) {
                android.graphics.drawable.Drawable ic =
                        org.telegram.ox.ui.icon.OxProviderIcons.loadModelIcon(
                                this, labels[i], agent.providerId, darkSheet, 22f);
                items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                        labels[i], false, labels[i].equals(curModel), ic);
            }
            org.telegram.ox.ui.component.OxDialog.sheet(this, "切换模型", items, which -> {
                String picked = labels[which];
                agent.model = picked;
                org.telegram.ox.OxAgentStore.saveAgent(agent);
                chat.setModelLabel(picked);
            });
        });
    }

    /**
     * 读真实权限状态（LB29）。
     *
     * <p>ADB 与 Shizuku 各自回读，读不到标 false——不写「已授权」冒充。
     */
    @NonNull
    private org.telegram.ox.ui.shell.OxPermissionPillView.Entry[] readPermissionEntries() {
        java.util.List<org.telegram.ox.ui.shell.OxPermissionPillView.Entry> out =
                new java.util.ArrayList<>();
        try {
            out.add(new org.telegram.ox.ui.shell.OxPermissionPillView.Entry("ADB",
                    org.telegram.ox.OxAdbLevel.wireless(this)
                            == org.telegram.ox.OxAdbLevel.Wireless.CONNECTED));
        } catch (Throwable unavailable) {
            out.add(new org.telegram.ox.ui.shell.OxPermissionPillView.Entry("ADB", false));
        }
        try {
            out.add(new org.telegram.ox.ui.shell.OxPermissionPillView.Entry("Shizuku",
                    org.telegram.ox.OxAdbLevel.shizuku(this)
                            == org.telegram.ox.OxAdbLevel.Shizuku.RUNNING));
        } catch (Throwable unavailable) {
            out.add(new org.telegram.ox.ui.shell.OxPermissionPillView.Entry("Shizuku", false));
        }
        return out.toArray(new org.telegram.ox.ui.shell.OxPermissionPillView.Entry[0]);
    }

    private void setupRuntime() {
        org.telegram.ox.OxAgent agent = null;
        try {
            java.util.List<org.telegram.ox.OxAgent> all =
                    org.telegram.ox.OxAgentStore.listAgents();
            if (all != null && !all.isEmpty()) {
                String requested = getIntent().getStringExtra("agent_id");
                if (requested != null && !requested.isEmpty()) {
                    for (org.telegram.ox.OxAgent a : all) {
                        if (requested.equals(a.id)) {
                            agent = a;
                            break;
                        }
                    }
                }
                if (agent == null) {
                    agent = org.telegram.ox.OxAgentStore.resolveActiveAgent();
                }
                if (agent == null) agent = all.get(0);
            }
        } catch (Throwable t) {
            android.util.Log.w(TAG, "读 agent 失败", t);
        }
        if (agent == null) {
            agent = new org.telegram.ox.OxAgent();
            agent.id = org.telegram.ox.OxAgentStore.DEFAULT_AGENT_ID;
            agent.name = "Ox 助手";
        }
        if (agent.id != null && !agent.id.isEmpty()) {
            org.telegram.ox.OxMode.setActiveAgentId(agent.id);
        }
        currentAgent = agent;
        chat.setTitle(agent.name == null || agent.name.trim().isEmpty() ? "对话" : agent.name);
        // LB21 + LIVE08：思考强度的图形复杂度与请求同源，使用继承全局后的有效档位。
        chat.setThinkingEffort(agent.effectiveReasoningEffort());
        // LB20：模型胶囊显示有效模型名，点击从真实列表切换。
        chat.setModelLabel(agent.effectiveModel());
        final org.telegram.ox.OxAgent modelAgent = agent;
        chat.setOnModelClick(() -> pickModel(modelAgent));

        session=OxChatSession.open(agent);
        sessionObserver=this::renderSession;
    }

    @Override protected void onStart(){
        super.onStart();
        if(businessUi&&session!=null&&sessionObserver!=null){observing=true;session.observe(sessionObserver);}
    }
    @Override protected void onStop(){
        // 退出时把草稿写盘（D02）。空内容等于删除，不留空文件。
        if (chat != null && currentAgent != null) {
            org.telegram.ox.OxDrafts.save(this, currentAgent.id, chat.draftText());
        }
        if(observing&&session!=null&&sessionObserver!=null){session.detach(sessionObserver);observing=false;}
        if(questionDialog!=null){questionDialog.dismiss();questionDialog=null;shownQuestion=null;}
        super.onStop();
    }
    private void renderSession(OxChatSession.State state){
        if(!observing||isFinishing()||isDestroyed())return;
        // 真实工具阶段（LB34）：只按 session 报的实际事件切形态。
        chat.setToolStage(state.toolStage);
        boolean replaced=false;chat.setStreamingSender(state.speaker);
        if(state.version!=sessionVersion||!java.util.Objects.equals(lastSessionError,state.error)){
            List<ChatMessage> rows=new ArrayList<>();
            org.telegram.ox.OxChatEntry lastUser=null;
            for(OxChatEntry entry:state.entries){
                ChatMessage message=chatMessage(entry);
                // M4.1：这条路径每轮重建消息对象，必须同样套上默认展开，否则会覆盖历史加载时的值。
                message.defaultExpanded=defaultExpandedFor(message.kind);
                if(message.kind==ChatMessage.Kind.TOOL){String[] payload=parseFlatPayload(entry.payload);message.flatTitle=payload==null?null:payload[0];message.flatBody=payload==null?null:payload[1];}
                if("user".equals(entry.role))lastUser=entry;
                rows.add(message);
            }
            // LIVE07 / M4.19：不再把原始 HTTP/JSON 塞成裸露系统消息刷屏。
            // 只描述「最新一轮」的失败——旧失败不该在之后正常对话里常驻；
            // 原始报文只进「诊断详情」，且先经脱敏。
            String failureText="";
            String retryTargetId=null;
            if(lastUser!=null&&("failed".equals(lastUser.delivery)||"interrupted".equals(lastUser.delivery))){
                failureText=lastUser.deliveryError==null?"":lastUser.deliveryError;
                retryTargetId=lastUser.id;
            }
            if(failureText.isEmpty()&&!state.busy&&state.error!=null&&!state.error.isEmpty()){
                failureText=state.error;
                // 失败可能发生在更早的一条消息上（例如重试历史消息失败），
                // 这时最新一条用户消息是完成的，但仍应给出可点的「重试」目标。
                org.telegram.ox.OxChatEntry failedEntry=null;
                for(OxChatEntry entry:state.entries){
                    if(!"user".equals(entry.role))continue;
                    String delivery=entry.delivery==null?"":entry.delivery;
                    if("failed".equals(delivery)||"interrupted".equals(delivery)||"partial".equals(delivery))failedEntry=entry;
                }
                if(failedEntry!=null)retryTargetId=failedEntry.id;
            }
            if(failureText.isEmpty()){
                chat.bindErrorBanner(null,null,null,null);
            }else{
                final org.telegram.ox.OxModelErrorClassifier.Diagnosis diag=
                        org.telegram.ox.OxModelErrorClassifier.classify(failureText);
                final String targetId=retryTargetId;
                chat.bindErrorBanner(
                        diag,
                        targetId==null?null:()->{
                            chat.bindErrorBanner(null,null,null,null);
                            if(session!=null)session.retry(targetId);
                        },
                        ()->openCurrentAgentConfigAndRefresh(targetId),
                        ()->org.telegram.ox.ui.component.OxDialog.alert(
                                this,
                                "诊断详情（已脱敏）",
                                diag.title+"\n\n"+diag.summary+"\n\n── 服务端返回（脱敏） ──\n"
                                        +(diag.redactedRaw.isEmpty()?"（无额外原始报文）":diag.redactedRaw)));
            }
            chat.replaceConversation(rows,state.streaming);replaced=true;sessionVersion=state.version;lastSessionError=state.error;
        }
        if(!replaced){if(state.streaming.isEmpty())chat.clearStreamingText();else chat.setStreamingText(state.streaming);}
        OxChatSession.Question pending=state.question;
        if(pending==null){if(questionDialog!=null)questionDialog.dismiss();questionDialog=null;shownQuestion=null;return;}
        if(pending.id.equals(shownQuestion))return;
        if(questionDialog!=null)questionDialog.dismiss();shownQuestion=pending.id;
        android.widget.TextView body=new android.widget.TextView(this);body.setText(pending.name+"("+clip(pending.args,200)+")");
        body.setTextSize(14);body.setLineSpacing(0,1.35f);body.setTextColor(org.telegram.ox.ui.shell.OxMaterial.foreground(SkinEngine.isDark()));
        questionDialog=org.telegram.ox.ui.component.OxDialog.formDialogValidated(this,"允许执行工具？",body,"允许",()->{session.decide(pending.id,true);return true;},()->session.decide(pending.id,false));
    }
    /** R04：取本轮守卫事件的 turn_id（payload 优先，其次条目 turn_id）。 */
    @NonNull
    private static String guardTurnId(@Nullable OxChatEntry entry) {
        if (entry == null) return "";
        try {
            if (entry.payload != null) {
                String tid = new org.json.JSONObject(entry.payload).optString("turn_id", "");
                if (!tid.isEmpty()) return tid;
            }
        } catch (Throwable ignored) { }
        if (entry.turnId != null && !entry.turnId.isEmpty()) return entry.turnId;
        return OxConversation.id(entry);
    }

    /** R04 / D06：取被后置控制改写前的原文（payload 优先，其次 context_message）。 */
    @NonNull
    private static String guardRawText(@Nullable OxChatEntry entry) {
        if (entry == null) return "（原文未保留）";
        try {
            if (entry.payload != null) {
                String raw = new org.json.JSONObject(entry.payload).optString("raw", "");
                if (!raw.isEmpty()) return raw;
            }
        } catch (Throwable ignored) { }
        try {
            if (entry.contextMessage != null) {
                String raw = new org.json.JSONObject(entry.contextMessage)
                        .optString("ox_guard_raw_original", "");
                if (!raw.isEmpty()) return raw;
            }
        } catch (Throwable ignored) { }
        return "（原文未保留）";
    }

    /** LIVE07 / S04：就地打开当前 Agent 的接入与模型配置，保存后刷新当前会话有效模型/思考强度（保留聊天草稿，不重复发消息）。 */
    private void openCurrentAgentConfigAndRefresh(@Nullable String retryTargetId) {
        if (currentAgent == null) return;
        org.telegram.ox.OxAgent fresh = org.telegram.ox.OxAgentStore.loadAgent(currentAgent.id);
        final org.telegram.ox.OxAgent editing = fresh != null ? fresh : currentAgent;
        OxAgentConfig.show(this, editing, () -> {
            currentAgent = editing;
            chat.setTitle(editing.name == null || editing.name.trim().isEmpty() ? "对话" : editing.name);
            chat.setThinkingEffort(editing.effectiveReasoningEffort());
            chat.setModelLabel(editing.effectiveModel());
            if (retryTargetId != null && session != null) {
                org.telegram.ox.ui.component.OxDialog.confirm(
                        this,
                        "配置已保存",
                        "是否立即用更新后的配置重试上一条失败消息？（不会重复新建用户消息，当前输入框草稿保持不变）",
                        "立即重试",
                        () -> {
                            chat.bindErrorBanner(null, null, null, null);
                            session.retry(retryTargetId);
                        });
            }
        });
    }

    private void quote(OxChatEntry entry,OxChatEntry quoted){
        if(quoted==null)return;
        entry.replyToId=quoted.id==null?OxChatEntry.deriveId(quoted.role,quoted.ts,quoted.content):quoted.id;
        entry.replyToSender="assistant".equals(quoted.role)?currentAgent.name:"我";
        entry.replyToText=clip(quoted.content,200);
    }

    /** payload JSON → {title, body}。读不出返回 null。 */
    @Nullable
    private static String[] parseFlatPayload(@Nullable String payload) {
        if (payload == null || payload.isEmpty()) return null;
        try {
            org.json.JSONObject o = new org.json.JSONObject(payload);
            return new String[]{o.optString("t", ""), o.optString("b", "")};
        } catch (Throwable t) {
            return null;
        }
    }

    // ══════════════════════════════════════════════════════════
    // 附件
    // ══════════════════════════════════════════════════════════

    @Override protected void onActivityResult(int request,int result,@Nullable android.content.Intent data){
        super.onActivityResult(request,result,data);
        if(request==OxAttachmentController.PICK && attachmentDraft!=null)attachmentDraft.result(result,data);
    }
    @Override protected void onPostResume(){super.onPostResume();if(attachmentDraft!=null)attachmentDraft.resumePreview();}
    @Override protected void onSaveInstanceState(Bundle state){
        if(chat!=null)chat.saveDraft(state);
        if(currentAgent!=null)state.putString("ox.chat.agent",currentAgent.id);
        if(attachmentDraft!=null)attachmentDraft.save(state);
        super.onSaveInstanceState(state);
    }
    private boolean acceptAttachment(java.io.File file,String name,String mime,boolean image,String originalSha256,String caption,String messageId,long timestamp){
        if(currentAgent==null||session==null)return false;
        OxChatEntry entry=new OxChatEntry("user",caption,timestamp,image?file.getPath():null);entry.id=messageId;
        entry.filePath=image?null:file.getPath();entry.fileName=name;entry.attachmentMime=mime;entry.attachmentSha256=originalSha256;entry.attachmentBytes=file.length();
        if(!image&&caption.isEmpty())entry.content="📎 "+name;
        quote(entry,chat.quotingEntry());
        if(!session.enqueue(entry))return false;
        // F-03：附件发出去了，清掉输入框上方的附件条。
        chat.clearAttachment();
        chat.clearQuote();
        return true;
    }

    // ══════════════════════════════════════════════════════════
    // 长按菜单的落地动作
    // ══════════════════════════════════════════════════════════

    private void deleteEntry(@NonNull OxChatEntry entry) {
        if(session!=null)session.delete(entry);
    }

    private void toggleTag(@NonNull OxChatEntry entry) {
        if(session!=null)session.edit(entries->OxConversation.toggleStar(entries,OxConversation.id(entry)));
    }

    /** 往聊天里插一条系统提示。 */
    private void appendSystemLine(@NonNull String text) {
        OxChatEntry e = new OxChatEntry("system", text, System.currentTimeMillis());
        chat.adapter().append(chatMessage(e));
        chat.scrollToBottom();
    }

    @NonNull
    private static String clip(@Nullable String s, int max) {
        if (s == null) return "";
        return s.length() <= max ? s : s.substring(0, max) + "…";
    }

    /**
     * 按当前会话作用域解析页面底色（2026-11-12，UI-14）。
     *
     * <p>0 表示「没有作用域覆盖，用默认」。非 0 时调用方用它当 DecorView 底色。
     *
     * <p>为什么要有这个判断：现代材质模式下 DecorView 底色是
     * {@code OxMaterial.background(dark)} 硬编码的，完全绕过 SkinEngine。
     * 只有真的存在作用域覆盖时才值得覆盖它——否则全局解析结果也会被
     * 当成「作用域色」，语义就混了。
     */
    private int scopedPageBackground() {
        try {
            if (org.telegram.ox.ui.skin.SkinEngine.document() == null) return 0;
            org.telegram.ox.ui.skin.ScopeKey sk = currentAgent == null
                    ? org.telegram.ox.ui.skin.ScopeKey.GLOBAL
                    : org.telegram.ox.ui.skin.ScopeKey.ofAgent(dialogId(), currentAgent.id);
            if (org.telegram.ox.ui.skin.SkinEngine.document().scopeChain(sk).isEmpty()) {
                return 0;
            }
            org.telegram.ox.ui.skin.ResolvedStyle page =
                    org.telegram.ox.ui.skin.SkinEngine.resolve(
                            "page", null, org.telegram.ox.ui.skin.SkinEngine.STATE_DEFAULT, sk);
            return page.color("background", 0);
        } catch (Throwable t) {
            return 0;
        }
    }

    private void applyBarColors() {
        int bg = 0xFFF6F2E9;
        if (SkinEngine.document() != null) {
            // 2026-11-12（UI-14）：状态栏/导航栏也跟着会话作用域走，
            // 否则页面变红了、状态栏还是全局色，接缝处会露馅。
            org.telegram.ox.ui.skin.ScopeKey sk = currentAgent == null
                    ? org.telegram.ox.ui.skin.ScopeKey.GLOBAL
                    : org.telegram.ox.ui.skin.ScopeKey.ofAgent(dialogId(), currentAgent.id);
            org.telegram.ox.ui.skin.ResolvedStyle page =
                    SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, sk);
            bg = page.color("background", 0xFFF6F2E9);
        }
        getWindow().setStatusBarColor(bg);
        getWindow().setNavigationBarColor(bg);
        // DecorView 也要上色。
        //
        // edge-to-edge 下内容延伸到状态栏后面，DecorView 的底色会从
        // 状态栏那条缝里透出来。不设的话是系统默认黑，浅色皮肤下
        // 顶部就是一条黑带。
        getWindow().getDecorView().setBackgroundColor(bg);
    }

    /**
     * 状态栏图标改成深色，配浅色底。
     *
     * <p>必须在 {@code setContentView} 之后调用：那之前 DecorView 还没建，
     * {@code getInsetsController()} 会返回 null 然后 NPE。
     */
    private void applyLightSystemBars() {
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            // 2026-11-12（UI-14）：把作用域解析出的页面底色传进去。
            // 不传的话 styleSystemBars 会用 OxMaterial.background(dark) 硬编码色，
            // 把 applyBarColors() 里算好的作用域色覆盖掉。
            org.telegram.ox.ui.shell.OxMaterialScene.styleSystemBars(
                    this, org.telegram.ox.ui.skin.SkinEngine.isDark(), scopedPageBackground());
            return;
        }
        if (android.os.Build.VERSION.SDK_INT < 30) return;
        try {
            android.view.WindowInsetsController c = getWindow().getInsetsController();
            if (c == null) return;
            int mask = android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                    | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
            // 深色皮肤要浅色图标。原来无条件设 LIGHT，深色下图标变黑看不见。
            if (org.telegram.ox.ui.skin.SkinEngine.isDark()) {
                c.setSystemBarsAppearance(0, mask);
            } else {
                c.setSystemBarsAppearance(mask, mask);
            }
        } catch (Throwable t) {
            org.telegram.ox.OxLog.ignorable("OxChatActivity", "低版本系统不支持该 API", t);
            // 拿不到就算了，只是图标颜色
        }
    }

    private void loadSkinIfNeeded() {
        // 1. 用户存过的当前皮肤
        try {
            org.telegram.ox.ui.skin.SkinStore store =
                    new org.telegram.ox.ui.skin.SkinStore(getFilesDir());
            SkinDocument saved = store.loadCurrent(SkinDocument.TARGET_OXUI);
            if (saved != null) {
                SkinEngine.setDocument(saved, saved.tokens, saved.isDark());
                return;
            }
        } catch (Throwable t) {
        org.telegram.ox.OxLog.w("OxChatActivity", "操作失败", t);
        }

        if (SkinEngine.document() != null) return;
        try {
            InputStream in = getAssets().open(ASSET);
            byte[] buf = new byte[in.available()];
            int read = in.read(buf);
            in.close();
            JSONObject all = new JSONObject(new String(buf, 0, read, "UTF-8"));
            JSONObject first = all.optJSONObject(org.telegram.ox.OxMode.isModernMaterialEnabled()
                    ? "qingmo-dark" : "qingmo-light");
            if (first != null) {
                SkinDocument doc = SkinDocument.fromJson(first);
                SkinEngine.setDocument(doc, doc.tokens, doc.isDark());
            }
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("OxChatActivity", "解析 JSON 失败", t);
        }
    }

    /**
     * F-01：收键盘，给附件面板让位置。
     *
     * <p>面板和输入法互斥——两个都占下半屏。收键盘是异步的，调用方要
     * 等 150ms 再展开面板，否则面板会按「键盘还占着」的尺寸算位置。
     */
    private void hideImeForPanel() {
        try {
            android.view.WindowInsetsController c = getWindow().getInsetsController();
            if (c != null) {
                c.hide(android.view.WindowInsets.Type.ime());
                return;
            }
        } catch (Throwable ignored) {
            // 老系统没有 WindowInsetsController，走下面的 IMM。
        }
        try {
            android.view.inputmethod.InputMethodManager imm =
                    (android.view.inputmethod.InputMethodManager)
                            getSystemService(INPUT_METHOD_SERVICE);
            if (imm != null && chat.getWindowToken() != null) {
                imm.hideSoftInputFromWindow(chat.getWindowToken(), 0);
            }
        } catch (Throwable t) {
            org.telegram.ox.OxLog.ignorable("OxChatActivity", "收键盘失败", t);
        }
    }

}
