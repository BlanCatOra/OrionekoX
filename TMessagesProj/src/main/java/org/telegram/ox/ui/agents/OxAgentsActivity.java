package org.telegram.ox.ui.agents;

import android.app.Activity;
import android.os.Bundle;
import android.view.ViewGroup;
import android.widget.FrameLayout;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.ui.skin.SkinDocument;
import org.telegram.ox.memory.OxMemoryStoreImpl;
import org.telegram.ox.ui.skin.SkinEngine;

import java.io.InputStream;

/**
 * C4 验收页：Agent 列表 ↔ 资料页。
 *
 * <pre>
 * adb shell am start -n <pkg>/org.telegram.ox.ui.agents.OxAgentsActivity
 * </pre>
 */
public class OxAgentsActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {

    /** 选头像的请求码（E01）。 */
    private static final int PICK_AVATAR = 0x0A71;
    /** 选完图后等回调的目标 agent id。 */
    @Nullable private String avatarPickAgentId;
    /** 选完图后回传给编辑器的回调。 */
    @Nullable private java.util.function.Consumer<String> avatarPickDone;

    private static final String ASSET = "oxskin/all-skins.json";

    @NonNull private FrameLayout host = null;
    @NonNull private OxAgentListView listView = null;
    @Nullable private String profileId;
    /** M3.5：资料页当前副标题与头像，改名事件到达时一起回填。 */
    @NonNull private String profileSubtitle = "";
    @Nullable private OxAgentProfileView profileView;
    @Nullable private Bundle listState;
    @Nullable private android.window.OnBackInvokedCallback systemBack;

    /** 直接打开某个 Agent 的资料页。不传就显示列表。 */
    public static final String EXTRA_PROFILE = "profile";

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        loadSkinIfNeeded();
        if(android.os.Build.VERSION.SDK_INT>=33){systemBack=this::handleNavigationBack;getOnBackInvokedDispatcher().registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT,systemBack);}
        if(savedInstanceState!=null)listState=savedInstanceState.getBundle("ox.agents.list");

        host = new FrameLayout(this);
        setContentView(host);
        // 状态栏留白：页面顶栏原来被状态栏盖住。
        // 用系统给的真实高度，不写死 48dp。
        org.telegram.ox.ui.shell.OxInsets.edgeToEdge(this);
        org.telegram.ox.ui.shell.OxInsets.applyBoth(host);
        // 页面进场：淡入 + 从右侧 16dp 滑入。
        org.telegram.ox.ui.motion.OxMotion.fadeSlideInX(host, org.telegram.ox.ui.motion.OxMotion.PAGE_ENTER_DX);
        applySystemBars();
        // 统一页面切换动画（M3 forward/backward）
        org.telegram.ox.ui.motion.OxMotion.applyPageTransition(this);

        String profile = savedInstanceState!=null&&savedInstanceState.containsKey("ox.agents.profile")?savedInstanceState.getString("ox.agents.profile"):getIntent().getStringExtra(EXTRA_PROFILE);
        if (profile != null && !profile.isEmpty()) {
            // 从聊天页顶栏过来，直接看这个 Agent 的资料
            org.telegram.ox.OxAgent found=org.telegram.ox.OxAgentStore.loadAgent(profile);
            if(found==null){
                // Accept an older caller's display name only when it is unambiguous.
                for(org.telegram.ox.OxAgent candidate:org.telegram.ox.OxAgentStore.listAgents()){
                    if(profile.equals(candidate.name)){if(found!=null){found=null;break;}found=candidate;}
                }
            }
            if(found!=null)showProfile(new OxAgentListView.Agent(found.id,found.name,found.archived?"已加入黑名单":""));
            else{showList();org.telegram.ox.ui.component.OxDialog.toast(this,"请选择要查看的 Agent");}
        } else {
            showList();
        }
    }

    @Override protected void onResume(){
        super.onResume();if(host!=null)host.post(()->{if(isFinishing()||isDestroyed())return;if(profileView!=null)profileView.onSkinChanged();else if(listView!=null)listView.onSkinChanged();});
    }
    private void handleNavigationBack(){
        String direct=getIntent().getStringExtra(EXTRA_PROFILE);
        if(profileId!=null && (direct==null||direct.isEmpty()))showList();else finish();
    }
    @Override public void onBackPressed(){handleNavigationBack();}
    @Override protected boolean handlesBackItself(){return true;}
    @Override protected void onSaveInstanceState(Bundle out){
        if(profileId==null && listView!=null){listState=new Bundle();listView.saveState(listState);}
        out.putString("ox.agents.profile",profileId);out.putBundle("ox.agents.list",listState);super.onSaveInstanceState(out);
    }
    /** M3.5：资料页/列表与存储实时同步（改名、换头像）。 */
    private final org.telegram.ox.OxIdentityEvents.Listener identityListener = change -> {
        if (change.agentId == null) return;
        runOnUiThread(() -> {
            if (isFinishing() || isDestroyed()) return;
            if (profileId != null && profileId.equals(change.agentId) && profileView != null) {
                profileView.setProfile(change.name, profileSubtitle, change.avatarPath);
            }
            if (listView != null) listView.reload();
        });
    };

    @Override protected void onDestroy(){
        org.telegram.ox.OxIdentityEvents.removeListener(identityListener);
        if(android.os.Build.VERSION.SDK_INT>=33 && systemBack!=null)getOnBackInvokedDispatcher().unregisterOnBackInvokedCallback(systemBack);
        super.onDestroy();
    }
    private void showList() {
        profileId=null;profileView=null;
        host.removeAllViews();
        listView = new OxAgentListView(this);
        listView.setOnAgentClick(agent -> showProfile(agent));
        host.addView(listView, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        if(listState!=null)listView.restoreState(listState);
    }

    private void showProfile(@NonNull OxAgentListView.Agent agent) {
        if(profileId==null && listView!=null){listState=new Bundle();listView.saveState(listState);}
        profileId=agent.id;
        profileSubtitle = agent.subtitle == null ? "" : agent.subtitle;
        host.removeAllViews();
        OxAgentProfileView profile = new OxAgentProfileView(this);profileView=profile;
        // 带上 avatarPath（E01）——资料页要能显示自定义头像。
        String avatarPath = null;
        for(org.telegram.ox.OxAgent current:org.telegram.ox.OxAgentStore.listAgents())
            if(current.id.equals(agent.id)){agent.archived=current.archived;avatarPath=current.avatarPath;break;}
        profile.setProfile(agent.name, agent.subtitle, avatarPath);
        profile.setBlocked(agent.archived);
        // LB04：元数据标签用真实配置，不是占位。
        profile.setMetaTags(metaTagsFor(agent.id));
        // LB11：封面显示真实模型和 Provider。
        org.telegram.ox.OxAgent coverConfig = null;
        for (org.telegram.ox.OxAgent x : org.telegram.ox.OxAgentStore.listAgents()) {
            if (x.id.equals(agent.id)) { coverConfig = x; break; }
        }
        if (coverConfig != null) {
            profile.setCoverInfo(
                    coverConfig.name == null ? "" : coverConfig.name,
                    coverConfig.model == null ? "" : coverConfig.model,
                    org.telegram.ox.OxHarnessAdapter.label(coverConfig.harness) == null
                            ? "" : org.telegram.ox.OxHarnessAdapter.label(coverConfig.harness));
        }
        profile.setOnBack(this::handleNavigationBack);
        // 更多：底部面板
        profile.setOnMore(() -> {
            // Provider 配置（F01）。
            //
            // OxAgentConfig.show 原来只在「新建 Agent」时调一次——建完之后
            // 想改 Base URL、Key 或换模型，没有任何入口。F01 要求「全局
            // Provider 管理」，建完就锁死不算管理。
            // F-10：删掉「编辑资料」和「Provider 配置」两个二级入口。
            // 两者都已平铺到资料页（编辑按钮 / Provider 配置行），
            // 「更多」只剩删除。
            org.telegram.ox.ui.component.OxDialog.Item[] items = {
                    new org.telegram.ox.ui.component.OxDialog.Item("\u5220\u9664 Agent", true, false,
                            new org.telegram.ox.ui.icon.OxIconDrawable(
                                    org.telegram.ox.ui.icon.OxIcons.get("trash"))),
            };
            org.telegram.ox.ui.component.OxDialog.sheet(this, "\u66f4\u591a", items, which -> deleteAgent(agent));
        });

        // 设定文件：跳到 7-3 的页面
        profile.setOnFiles(() -> startActivity(new android.content.Intent(this,
                org.telegram.ox.ui.files.OxFilesActivity.class).putExtra("agent_id",agent.id)));

        // 拉黑：确认后标记 archived，从列表隐藏
        profile.setOnBlock(() -> org.telegram.ox.ui.component.OxDialog.confirm(
                this,
                agent.archived?"移出黑名单":"加入黑名单",
                agent.archived?"移出后，这个 Agent 会重新出现在列表中。":"加入后，这个 Agent 会从正常列表移入黑名单，对话记录保留。",
                agent.archived?"移出":"加入",
                () -> {
                    try {
                        org.telegram.ox.OxAgent a =
                                org.telegram.ox.OxAgentStore.loadAgent(agent.id);
                        if (a == null) {
                            // name 不是 id，按名字找
                            for (org.telegram.ox.OxAgent x :
                                    org.telegram.ox.OxAgentStore.listAgents()) {
                                if (x.id.equals(agent.id)) {
                                    a = x;
                                    break;
                                }
                            }
                        }
                        if(a==null)throw new IllegalStateException("找不到这个 Agent");
                        boolean next=!a.archived;a.archived=next;org.telegram.ox.OxAgentStore.saveAgent(a);
                        org.telegram.ox.OxAgent stored=org.telegram.ox.OxAgentStore.loadAgent(a.id);
                        if(stored==null||stored.archived!=next)throw new IllegalStateException("状态未保存，请重试");
                        org.telegram.ox.ui.component.OxDialog.toast(this,next?"已加入黑名单":"已移出黑名单");
                        showList();
                    } catch (Throwable t) {
                        org.telegram.ox.ui.component.OxDialog.toast(this,
                                "\u64cd\u4f5c\u5931\u8d25\uff1a" + t.getMessage());
                    }
                }, !agent.archived));

        // 编辑：进编辑器
        profile.setOnEdit(() -> editAgent(agent, profile));
        // F-06：头像独立点击区，点头像走选图流程。
        profile.setOnAvatarClick(() -> pickAvatarFor(agent.id, profile));
        // F-10：Provider 配置平铺在资料页。
        profile.setOnProvider(() -> openProviderConfig(agent));

        // 文件数量
        java.io.File[] files = org.telegram.ox.OxAgentStore.workspaceDir(agent.id).listFiles();
        int count = 0;
        if (files != null) for (java.io.File file : files) if (file.isFile()) count++;
        profile.setFileCount(count);
        // M4.13：Provider 行也显示当前值，与设定文件同层同族。
        org.telegram.ox.OxAgent cfg = org.telegram.ox.OxAgentStore.loadAgent(agent.id);
        if (cfg == null) {
            for (org.telegram.ox.OxAgent x : org.telegram.ox.OxAgentStore.listAgents()) {
                if (x.id.equals(agent.id)) { cfg = x; break; }
            }
        }
        if (cfg != null) {
            String providerLabel =
                    org.telegram.ox.ui.icon.OxProviderIcons.presetForProviderId(cfg.providerId).name;
            if (cfg.effectiveModel() != null && !cfg.effectiveModel().trim().isEmpty()) {
                providerLabel = providerLabel + " · " + cfg.effectiveModel().trim();
            }
            profile.setProviderValue(providerLabel);
        } else {
            profile.setProviderValue(null);
        }
        host.addView(profile, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
    }

    /**
     * 这个 Agent 的元数据标签（LB04）。
     *
     * <p>全部取自真实配置：接入方式、模型名、工具数、记忆条数。取不到的
     * 项不写占位——宁可少一个标签，也不显示「未知」冒充数据。
     */
    @NonNull
    private java.util.List<String> metaTagsFor(@NonNull String agentId) {
        java.util.List<String> tags = new java.util.ArrayList<>();
        org.telegram.ox.OxAgent config = null;
        for (org.telegram.ox.OxAgent x : org.telegram.ox.OxAgentStore.listAgents()) {
            if (x.id.equals(agentId)) { config = x; break; }
        }
        if (config == null) return tags;

        String harness = org.telegram.ox.OxHarnessAdapter.label(config.harness);
        if (harness != null && !harness.isEmpty()) tags.add(harness);
        if (config.model != null && !config.model.trim().isEmpty()) tags.add(config.model.trim());
        // X-07：原来写的是 OxBuiltinTools.ALL.size()——那是内置工具总数，
        // 跟这个 Agent 无关。用户看到「35 个工具」但实际只开了 3 个，
        // 数字是错的。改成按该 Agent 的 toolsPolicy 数：deny 之外都算启用。
        int tools = 0;
        for (org.telegram.ox.OxTool tool : org.telegram.ox.OxBuiltinTools.ALL.values()) {
            if (!org.telegram.ox.OxTool.POLICY_DENY.equals(config.toolPolicy(tool))) tools++;
        }
        if (tools > 0) tags.add(tools + " 个工具");
        try {
            int memories = OxMemoryStoreImpl.get().count();
            if (memories > 0) tags.add(memories + " 条记忆");
        } catch (Throwable unavailable) {
            // 记忆库读不到就不显示这一项，不写 0 冒充「没有记忆」。
        }
        return tags;
    }

    /**
     * 打开 Provider 配置（F01）。
     *
     * <p>读最新的 Agent 记录再打开，不用界面上的旧快照——用户可能刚在
     * 别处改过。
     */
    private void openProviderConfig(@NonNull OxAgentListView.Agent agent) {
        org.telegram.ox.OxAgent found = null;
        for (org.telegram.ox.OxAgent x : org.telegram.ox.OxAgentStore.listAgents()) {
            if (x.id.equals(agent.id)) { found = x; break; }
        }
        if (found == null) {
            org.telegram.ox.ui.component.OxDialog.toast(this, "读不到这个 Agent 的配置");
            return;
        }
        org.telegram.ox.ui.chat.OxAgentConfig.show(this, found, () -> showProfile(agent));
    }

    /** 编辑 Agent：进编辑器。 */
    /**
     * F-06：编辑 = 只改昵称。
     *
     * <p>原来这里打开 {@code OxAgentEditor}——一个含昵称、温度、maxTokens、
     * 头像、provider、toolPolicy 的完整编辑器。用户点「编辑」看到一大堆
     * 参数，不是「改个名字」。
     *
     * <p>现在只弹昵称输入框，单行，最多 20 字。头像走独立入口
     * （{@link OxAgentProfileView#setOnAvatarClick}）。
     */
    private void editAgent(@NonNull OxAgentListView.Agent agent,
                           @NonNull OxAgentProfileView profile) {
        org.telegram.ox.OxAgent found = null;
        for (org.telegram.ox.OxAgent x : org.telegram.ox.OxAgentStore.listAgents()) {
            if (x.id.equals(agent.id)) { found = x; break; }
        }
        if (found == null) {
            org.telegram.ox.ui.component.OxDialog.toast(this,
                    "\u627e\u4e0d\u5230\u8fd9\u4e2a Agent");
            return;
        }
        final org.telegram.ox.OxAgent a = found;
        android.widget.EditText input = new android.widget.EditText(this);
        input.setText(a.name == null ? "" : a.name);
        input.setSingleLine(true);
        input.setSelection(input.getText().length());
        // 最多 20 字（F-06 要求）。
        input.setFilters(new android.text.InputFilter[]{
                new android.text.InputFilter.LengthFilter(20)});
        org.telegram.ox.ui.component.OxDialog.editText(this,
                "\u4fee\u6539\u6635\u79f0", input, "\u4fdd\u5b58",
                name -> {
                    String trimmed = name == null ? "" : name.trim();
                    if (trimmed.isEmpty()) {
                        org.telegram.ox.ui.component.OxDialog.toast(this,
                                "\u6635\u79f0\u4e0d\u80fd\u4e3a\u7a7a");
                        return;
                    }
                    String before = a.name;
                    a.name = trimmed;
                    boolean saved = org.telegram.ox.OxAgentStore.saveAgent(a);
                    if (!saved) {
                        // M3.5：写盘失败不提示成功，也不改界面上的旧名字。
                        a.name = before;
                        org.telegram.ox.ui.component.OxDialog.toast(this, "保存失败，请重试");
                        return;
                    }
                    // 立即更新当前页显示（其它页面由身份事件驱动）。
                    profile.setProfile(trimmed, profileSubtitle);
                });
    }

    /**
     * F-06：头像独立入口。
     *
     * <p>点头像 → 选图 → 裁切 → 存盘 → 刷新资料页。和「编辑」（只改昵称）
     * 完全分开，照 RikkaHub 的 Change Avatar 做法。
     */
    /**
     * F-05：点头像先弹四选项 sheet，照 RikkaHub 的 Change Avatar。
     *
     * <p>原来直接打开选图器——用户不一定有合适的图片，用 emoji 或贴个
     * 链接更快。现在给四个出口：从相册选 / 用 Emoji / 输入图片地址 / 恢复默认。
     */
    private void pickAvatarFor(@NonNull String agentId,
                               @NonNull OxAgentProfileView profile) {
        String[] labels = {"\u4ece\u76f8\u518c\u9009", "\u7528 Emoji",
                "\u8f93\u5165\u56fe\u7247\u5730\u5740", "\u6062\u590d\u9ed8\u8ba4"};
        org.telegram.ox.ui.component.OxDialog.list(this, labels, which -> {
            switch (which) {
                case 0:
                    pickAvatarFromGallery(agentId, profile);
                    break;
                case 1:
                    pickAvatarEmoji(agentId, profile);
                    break;
                case 2:
                    inputAvatarUrlFor(agentId, profile);
                    break;
                default:
                    saveAvatarPath(agentId, profile, "");
                    break;
            }
        });
    }

    /** 从相册选：走原有的选图 + 裁切流程。 */
    private void pickAvatarFromGallery(@NonNull String agentId,
                                       @NonNull OxAgentProfileView profile) {
        avatarPickAgentId = agentId;
        avatarPickDone = path -> {
            if (path == null || path.isEmpty()) return;
            saveAvatarPath(agentId, profile, path);
        };
        try {
            android.content.Intent i = new android.content.Intent(
                    android.content.Intent.ACTION_OPEN_DOCUMENT);
            i.setType("image/*");
            i.addCategory(android.content.Intent.CATEGORY_OPENABLE);
            i.addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION);
            startActivityForResult(i, PICK_AVATAR);
        } catch (Throwable t) {
            avatarPickAgentId = null;
            avatarPickDone = null;
            org.telegram.ox.ui.component.OxDialog.alert(this, "\u6253\u4e0d\u5f00\u56fe\u7247\u9009\u62e9\u5668",
                    "\u8bf7\u786e\u8ba4\u7cfb\u7edf\u6587\u4ef6\u5e94\u7528\u53ef\u7528\uff0c\u7a0d\u540e\u91cd\u8bd5\u3002");
        }
    }

    /** 用 Emoji 当头像：渲染成 256×256 PNG 存盘，和相册头像走同一条路径。 */
    private void pickAvatarEmoji(@NonNull String agentId,
                                 @NonNull OxAgentProfileView profile) {
        String[] emojis = {"\uD83D\uDE00", "\uD83D\uDE0E", "\uD83E\uDD16", "\uD83D\uDC31",
                "\uD83D\uDC3B", "\uD83E\uDD80", "\uD83D\uDC38", "\uD83E\uDD8A",
                "\uD83D\uDC2F", "\uD83C\uDF1F", "\u2B50", "\uD83D\uDD25"};
        org.telegram.ox.ui.component.OxDialog.list(this, emojis, which -> {
            java.io.File dir = new java.io.File(getFilesDir(), "oxavatar");
            if (!dir.exists() && !dir.mkdirs()) {
                org.telegram.ox.ui.component.OxDialog.toast(this, "\u4fdd\u5b58\u5931\u8d25");
                return;
            }
            java.io.File out = new java.io.File(dir, "agent-" + agentId + ".png");
            android.graphics.Bitmap bmp = android.graphics.Bitmap.createBitmap(
                    256, 256, android.graphics.Bitmap.Config.ARGB_8888);
            android.graphics.Canvas c = new android.graphics.Canvas(bmp);
            c.drawColor(org.telegram.ox.ui.shell.OxMaterial.surface(
                    org.telegram.ox.ui.skin.SkinEngine.isDark()));
            android.graphics.Paint paint = new android.graphics.Paint(
                    android.graphics.Paint.ANTI_ALIAS_FLAG);
            paint.setTextSize(200f);
            paint.setTextAlign(android.graphics.Paint.Align.CENTER);
            android.graphics.Paint.FontMetrics fm = paint.getFontMetrics();
            float cy = 128f - (fm.ascent + fm.descent) / 2f;
            c.drawText(emojis[which], 128f, cy, paint);
            try (java.io.FileOutputStream fos = new java.io.FileOutputStream(out)) {
                bmp.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, fos);
            } catch (Throwable t) {
                org.telegram.ox.OxLog.w("OxAgents", "\u4fdd\u5b58 emoji \u5934\u50cf\u5931\u8d25", t);
                org.telegram.ox.ui.component.OxDialog.toast(this, "\u4fdd\u5b58\u5931\u8d25");
                return;
            } finally {
                bmp.recycle();
            }
            saveAvatarPath(agentId, profile, out.getAbsolutePath());
        });
    }

    /** 输入图片地址：校验 http(s) 后存盘。 */
    private void inputAvatarUrlFor(@NonNull String agentId,
                                   @NonNull OxAgentProfileView profile) {
        android.widget.EditText input = new android.widget.EditText(this);
        input.setSingleLine(true);
        input.setHint("https://...");
        org.telegram.ox.ui.component.OxDialog.editText(this,
                "\u8f93\u5165\u56fe\u7247\u5730\u5740", input, "\u4fdd\u5b58",
                url -> {
                    String trimmed = url == null ? "" : url.trim();
                    if (!trimmed.startsWith("http://") && !trimmed.startsWith("https://")) {
                        org.telegram.ox.ui.component.OxDialog.toast(this,
                                "\u5730\u5740\u9700\u8981\u4ee5 http:// \u6216 https:// \u5f00\u5934");
                        return;
                    }
                    saveAvatarPath(agentId, profile, trimmed);
                });
    }

    /** 统一存盘 + 刷新。 */
    private void saveAvatarPath(@NonNull String agentId,
                                @NonNull OxAgentProfileView profile,
                                @NonNull String path) {
        org.telegram.ox.OxAgent a = org.telegram.ox.OxAgentStore.loadAgent(agentId);
        if (a == null) return;
        a.avatarPath = path;
        org.telegram.ox.OxAgentStore.saveAgent(a);
        profile.setProfile(a.name == null ? agentId : a.name, "");
    }

    /** F-06 原实现，保留给「完整设置」入口（如果以后需要）。 */
    private void editAgentFull(@NonNull OxAgentListView.Agent agent,
                               @NonNull OxAgentProfileView profile) {
        try {
            org.telegram.ox.OxAgent found = null;
            for (org.telegram.ox.OxAgent x : org.telegram.ox.OxAgentStore.listAgents()) {
                if (x.id.equals(agent.id)) {
                    found = x;
                    break;
                }
            }
            if (found == null) {
                org.telegram.ox.ui.component.OxDialog.toast(this,
                        "\u627e\u4e0d\u5230\u8fd9\u4e2a Agent");
                return;
            }
            final org.telegram.ox.OxAgent a = found;
            org.telegram.ox.ui.agents.OxAgentEditor.Result init =
                    new org.telegram.ox.ui.agents.OxAgentEditor.Result();
            init.name = a.name;
            init.temperature = (float) a.temperature;
            init.maxTokens = a.maxTokens;
            init.avatar=a.avatarPath;init.provider=a.providerId;init.toolPolicy="保留现有逐项权限";
            // 宿主提供选图实现（E01）：编辑器是 Dialog，拿不到
            // onActivityResult，所以由 Activity 开选择器、裁切、存盘。
            final String pickAgentId = a.id;
            org.telegram.ox.ui.agents.OxAgentEditor.setOnPickAvatar(done -> {
                avatarPickAgentId = pickAgentId;
                avatarPickDone = done;
                try {
                    android.content.Intent i = new android.content.Intent(
                            android.content.Intent.ACTION_OPEN_DOCUMENT);
                    i.setType("image/*");
                    i.addCategory(android.content.Intent.CATEGORY_OPENABLE);
                    i.addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    startActivityForResult(i, PICK_AVATAR);
                } catch (Throwable t) {
                    avatarPickAgentId = null;
                    avatarPickDone = null;
                    org.telegram.ox.ui.component.OxDialog.alert(this, "打不开图片选择器",
                            "请确认系统文件应用可用，稍后重试。");
                }
            });
            org.telegram.ox.ui.agents.OxAgentEditor.show(this, a.id, init,
                    result -> {
                        // Only profile/sampling fields belong to this editor. Routing and
                        // individual tool permissions retain their existing configurations.
                        org.telegram.ox.OxAgent updated=org.telegram.ox.OxAgentStore.loadAgent(a.id);
                        if(updated==null){org.telegram.ox.ui.component.OxDialog.toast(this,"保存失败，请重试");return false;}
                        updated.name=result.name;updated.avatarPath=result.avatar;
                        updated.temperature=result.temperature;updated.maxTokens=result.maxTokens;
                        org.telegram.ox.OxAgentStore.saveAgent(updated);
                        org.telegram.ox.OxAgent stored=org.telegram.ox.OxAgentStore.loadAgent(a.id);
                        if(stored==null||!java.util.Objects.equals(stored.name,result.name)
                                ||!java.util.Objects.equals(stored.avatarPath,result.avatar)
                                ||Math.abs(stored.temperature-result.temperature)>.0001||stored.maxTokens!=result.maxTokens){
                            org.telegram.ox.ui.component.OxDialog.toast(this,"保存失败，修改仍保留在编辑器中");return false;}
                        showProfile(new OxAgentListView.Agent(stored.id,stored.name,agent.subtitle));
                        return true;
                    });
        } catch (Throwable t) {
            org.telegram.ox.ui.component.OxDialog.toast(this,
                    "\u6253\u5f00\u7f16\u8f91\u5668\u5931\u8d25\uff1a" + t.getMessage());
        }
    }

    /**
     * 选完头像图（E01）。
     *
     * <p>读图 → 缩到 512 边 → 圆裁 → 存 files/oxavatars/<id>.png →
     * 把路径回传给编辑器。任何一步失败都给明确提示，不静默吞掉。
     */
    @Override
    protected void onActivityResult(int requestCode, int resultCode, android.content.Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode != PICK_AVATAR) return;
        java.util.function.Consumer<String> done = avatarPickDone;
        String agentId = avatarPickAgentId;
        avatarPickDone = null;
        avatarPickAgentId = null;
        if (done == null) return;
        if (resultCode != RESULT_OK || data == null || data.getData() == null) {
            // 用户取消：不动现有头像，也不报错。
            done.accept(null);
            return;
        }
        try {
            android.net.Uri uri = data.getData();
            android.graphics.Bitmap raw;
            try (java.io.InputStream in = getContentResolver().openInputStream(uri)) {
                raw = android.graphics.BitmapFactory.decodeStream(in);
            }
            if (raw == null) {
                org.telegram.ox.ui.component.OxDialog.alert(this, "这张图读不出来",
                        "可能不是图片格式，或文件已损坏。换一张试试。");
                done.accept(null);
                return;
            }
            // 先进裁切页（E01）。
            //
            // 原来选完图直接「缩到 512 → 圆裁 → 存盘」——用户没法调裁切
            // 范围，头像里人脸偏一点就只能重选。E01 要求「选择图片后支持
            // 裁切、缩放和保存」，所以这里把原图交给裁切页，用户拖角
            // 调框、点保存才落盘。
            showAvatarCrop(raw, agentId, done);
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxAgentsActivity", "处理头像失败", t);
            org.telegram.ox.ui.component.OxDialog.alert(this, "处理头像失败",
                    t.getMessage() == null ? t.getClass().getSimpleName() : t.getMessage());
            done.accept(null);
        }
    }

    /**
     * 把裁切框映射回原图坐标（E01）。
     *
     * <p>ImageView 用 FIT_CENTER 显示原图：图片按比例缩放后居中，两侧或
     * 上下留黑边。裁切框是相对 View 的坐标，要减掉黑边偏移、再除以缩放
     * 比例，才是原图上的像素位置。
     *
     * <p>抽成静态方法是为了能单测——这段算法最容易出错（偏移方向、
     * 缩放比例、越界钳制），而模拟器上选图链路不可靠，靠真机验不出来。
     *
     * @return {x, y, w, h}，已钳制在原图范围内
     */
    @NonNull
    /** 裁切框映射：实现移到 OxCropHandlesView，两处共用。 */
    static int[] mapCropToImage(@NonNull float[] box,
                                float viewW, float viewH, int imgW, int imgH) {
        return org.telegram.ox.ui.shell.OxCropHandlesView.mapCropToImage(
                box, viewW, viewH, imgW, imgH);
    }

    /** dp 转像素。 */
    private int dp(float value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    /**
     * 头像裁切页（E01）。
     *
     * <p>用 {@link org.telegram.ox.ui.shell.OxCropHandlesView}：四角可拖，
     * 框外压暗，框内保持原色。用户拖好框点「保存」才裁图落盘，点「取消」
     * 不动现有头像。
     *
     * <p>裁切算法：把框按 View 尺寸归一化，再乘原图尺寸——这样无论
     * View 多大、原图多大，裁出来的都是用户框住的那块。
     */
    private void showAvatarCrop(@NonNull android.graphics.Bitmap raw,
                                @Nullable String agentId,
                                @NonNull java.util.function.Consumer<String> done) {
        android.app.Dialog d = new android.app.Dialog(this);
        org.telegram.ox.ui.shell.OxPresentation.own(d, this);
        d.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE);

        android.widget.FrameLayout root = new android.widget.FrameLayout(this);
        root.setBackgroundColor(0xFF0A0C0E);

        // 图片铺满，裁切框叠在上面。
        android.widget.ImageView preview = new android.widget.ImageView(this);
        preview.setScaleType(android.widget.ImageView.ScaleType.FIT_CENTER);
        preview.setImageBitmap(raw);
        root.addView(preview, new android.widget.FrameLayout.LayoutParams(-1, -1));

        final org.telegram.ox.ui.shell.OxCropHandlesView crop =
                new org.telegram.ox.ui.shell.OxCropHandlesView(this);
        root.addView(crop, new android.widget.FrameLayout.LayoutParams(-1, -1));

        // 底部操作条。
        android.widget.LinearLayout bar = new android.widget.LinearLayout(this);
        bar.setOrientation(android.widget.LinearLayout.HORIZONTAL);
        bar.setGravity(android.view.Gravity.CENTER_VERTICAL);
        bar.setBackgroundColor(0xCC15181A);
        bar.setPadding(dp(16), dp(10), dp(16), dp(10));

        android.widget.TextView hint = new android.widget.TextView(this);
        hint.setText("拖四角调整裁切范围");
        hint.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12f);
        hint.setTextColor(0xFFB8BDC4);
        bar.addView(hint, new android.widget.LinearLayout.LayoutParams(0, -2, 1f));

        android.widget.TextView cancel = new android.widget.TextView(this);
        cancel.setText("取消");
        cancel.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 14f);
        cancel.setTextColor(0xFFD0D2D6);
        cancel.setPadding(dp(16), dp(8), dp(16), dp(8));
        cancel.setClickable(true);
        cancel.setOnClickListener(v -> { d.dismiss(); done.accept(null); });
        bar.addView(cancel, new android.widget.LinearLayout.LayoutParams(-2, -2));

        android.widget.TextView save = new android.widget.TextView(this);
        save.setText("保存");
        save.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 14f);
        save.setTextColor(0xFF141210);
        save.setBackgroundColor(0xFFC8EF6A);
        save.setPadding(dp(20), dp(8), dp(20), dp(8));
        save.setClickable(true);
        save.setOnClickListener(v -> {
            try {
                android.graphics.RectF box = crop.currentBox();
                float vw = crop.getWidth(), vh = crop.getHeight();
                if (vw <= 0 || vh <= 0) {
                    org.telegram.ox.ui.component.OxDialog.toast(this, "裁切框还没准备好");
                    return;
                }
                int[] r = mapCropToImage(
                        new float[]{box.left, box.top, box.right, box.bottom},
                        vw, vh, raw.getWidth(), raw.getHeight());
                int x = r[0], y = r[1], w = r[2], h = r[3];

                android.graphics.Bitmap part =
                        android.graphics.Bitmap.createBitmap(raw, x, y, w, h);
                String saved = org.telegram.ox.OxAvatar.save(this,
                        agentId == null ? "agent" : agentId, part);
                if (part != raw) part.recycle();
                d.dismiss();
                if (saved == null) {
                    org.telegram.ox.ui.component.OxDialog.alert(this, "头像保存失败",
                            "写不进应用目录，可能是存储空间不足。");
                    done.accept(null);
                    return;
                }
                done.accept(saved);
            } catch (Throwable t) {
                org.telegram.ox.OxLog.w("OxAgentsActivity", "裁切头像失败", t);
                org.telegram.ox.ui.component.OxDialog.alert(this, "裁切失败",
                        t.getMessage() == null ? t.getClass().getSimpleName() : t.getMessage());
            }
        });
        bar.addView(save, new android.widget.LinearLayout.LayoutParams(-2, -2));

        android.widget.FrameLayout.LayoutParams barLp = new android.widget.FrameLayout.LayoutParams(
                -1, -2, android.view.Gravity.BOTTOM);
        root.addView(bar, barLp);

        d.setContentView(root);
        if (d.getWindow() != null) {
            d.getWindow().setBackgroundDrawable(
                    new android.graphics.drawable.ColorDrawable(0xFF0A0C0E));
            d.getWindow().setLayout(-1, -1);
        }
        d.show();
    }

    /**
     * M4.14：删除 Agent 的确认面板。
     *
     * <p>原来是一个普通确认框，只写「对话记录和设定文件都会删掉」。现在改成带抓手的
     * 底部面板，逐项列出实际会删什么、会影响什么，再确认；取消什么都不动。
     */
    private void deleteAgent(@NonNull OxAgentListView.Agent agent) {
        org.telegram.ox.OxAgent target = null;
        for (org.telegram.ox.OxAgent x : org.telegram.ox.OxAgentStore.listAgents()) {
            if (x.id.equals(agent.id)) { target = x; break; }
        }
        if (target == null) {
            org.telegram.ox.ui.component.OxDialog.toast(this, "读不到这个 Agent");
            return;
        }
        final org.telegram.ox.OxAgent victim = target;

        android.app.Dialog dialog = new android.app.Dialog(this);
        android.widget.LinearLayout panel = new android.widget.LinearLayout(this);
        panel.setOrientation(android.widget.LinearLayout.VERTICAL);
        panel.setBackground(org.telegram.ox.ui.component.OxSheetChrome.panelBackground(
                this, org.telegram.ox.ui.shell.OxMaterial.surface(SkinEngine.isDark())));
        panel.addView(org.telegram.ox.ui.component.OxSheetChrome.handleArea(
                this, SkinEngine.isDark() ? 0x55FFFFFF : 0x33000000, false));

        android.widget.TextView title = new android.widget.TextView(this);
        title.setText("删除 Agent");
        title.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 18);
        title.setTypeface(org.telegram.ox.ui.font.OxFonts.medium(this));
        title.setIncludeFontPadding(false);
        title.setTextColor(org.telegram.ox.ui.shell.OxMaterial.foreground(SkinEngine.isDark()));
        title.setPadding(dp(24), dp(4), dp(24), dp(6));
        panel.addView(title);

        android.widget.TextView victimView = new android.widget.TextView(this);
        victimView.setText(victim.name == null || victim.name.isEmpty() ? victim.id : victim.name);
        victimView.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 14);
        victimView.setPadding(dp(24), 0, dp(24), dp(12));
        victimView.setTextColor(org.telegram.ox.ui.shell.OxMaterial.muted(SkinEngine.isDark()));
        panel.addView(victimView);

        // 逐项列出影响范围：条目本身可核对，而不是一句概括。
        String[] impacts = {
                "会话记录与全部消息",
                "设定文件与工作区文件",
                "记忆条目与检索索引",
                "群成员身份（会从群里移除）",
        };
        android.widget.LinearLayout list = new android.widget.LinearLayout(this);
        list.setOrientation(android.widget.LinearLayout.VERTICAL);
        list.setPadding(dp(24), 0, dp(24), dp(8));
        for (String impact : impacts) {
            android.widget.TextView row = new android.widget.TextView(this);
            row.setText("· " + impact);
            row.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 14);
            row.setPadding(0, dp(6), 0, dp(6));
            row.setTextColor(org.telegram.ox.ui.shell.OxMaterial.foreground(SkinEngine.isDark()));
            list.addView(row);
        }
        panel.addView(list);

        android.widget.TextView warn = new android.widget.TextView(this);
        warn.setText("删除后不能恢复。若要保留，请先到「数据与备份」导出。");
        warn.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12);
        warn.setPadding(dp(24), dp(4), dp(24), dp(16));
        warn.setTextColor(0xFFA32B22);
        panel.addView(warn);

        android.widget.LinearLayout actions = new android.widget.LinearLayout(this);
        actions.setOrientation(android.widget.LinearLayout.HORIZONTAL);
        actions.setPadding(dp(24), 0, dp(24), dp(20));

        android.widget.TextView cancel = new android.widget.TextView(this);
        cancel.setText("取消");
        cancel.setGravity(android.view.Gravity.CENTER);
        cancel.setPadding(0, dp(14), 0, dp(14));
        cancel.setClickable(true);
        org.telegram.ox.ui.shell.OxAction.apply(cancel,
                org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        android.widget.LinearLayout.LayoutParams cLp =
                new android.widget.LinearLayout.LayoutParams(0, -2, 1f);
        cLp.rightMargin = dp(8);
        actions.addView(cancel, cLp);

        android.widget.TextView confirm = new android.widget.TextView(this);
        confirm.setText("删除");
        confirm.setGravity(android.view.Gravity.CENTER);
        confirm.setPadding(0, dp(14), 0, dp(14));
        confirm.setClickable(true);
        org.telegram.ox.ui.shell.OxAction.apply(confirm,
                org.telegram.ox.ui.shell.OxAction.Role.DANGER);
        actions.addView(confirm, new android.widget.LinearLayout.LayoutParams(0, -2, 1f));
        panel.addView(actions);

        dialog.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE);
        dialog.setContentView(panel);
        cancel.setOnClickListener(v -> dialog.dismiss());
        confirm.setOnClickListener(v -> {
            boolean deleted = org.telegram.ox.OxAgentStore.deleteAgentWithRefs(this, victim.id);
            dialog.dismiss();
            if (deleted) {
                org.telegram.ox.ui.component.OxDialog.toast(this, "已删除");
                showList();
            } else {
                // 失败时目录已被回滚，数据保持原样。
                org.telegram.ox.ui.component.OxDialog.alert(this, "删除未完成",
                        "没有删干净，Agent 已恢复原样。请稍后重试，或先导出备份。");
                showList();
            }
        });
        dialog.show();
        if (dialog.getWindow() != null) {
            dialog.getWindow().setBackgroundDrawable(
                    new android.graphics.drawable.ColorDrawable(0x66000000));
            dialog.getWindow().setLayout(-1, -2);
            dialog.getWindow().setGravity(android.view.Gravity.BOTTOM);
        }
        org.telegram.ox.ui.motion.OxMotion.sheetIn(panel);
    }

    /**
     * 状态栏和导航栏跟皮肤走，图标改深色。
     *
     * <p>必须在 {@code setContentView} 之后调：那之前 DecorView 还没建。
     */
    private void applySystemBars() {
        if(org.telegram.ox.ui.shell.OxMaterial.enabled()){org.telegram.ox.ui.shell.OxMaterialScene.styleSystemBars(this,SkinEngine.isDark());return;}
        int bg = 0xFFF6F2E9;
        if (SkinEngine.document() != null) {
            org.telegram.ox.ui.skin.ResolvedStyle page =
                    SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
            bg = page.color("background", 0xFFF6F2E9);
        }
        getWindow().setStatusBarColor(bg);
        getWindow().setNavigationBarColor(bg);
        getWindow().getDecorView().setBackgroundColor(bg);
        if (android.os.Build.VERSION.SDK_INT < 30) return;
        try {
            android.view.WindowInsetsController c = getWindow().getInsetsController();
            if (c == null) return;
            int mask = android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                    | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
            c.setSystemBarsAppearance(mask, mask);
        } catch (Throwable t) {
        org.telegram.ox.OxLog.ignorable("OxAgentsActivity", "低版本系统不支持该 API", t);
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
        org.telegram.ox.OxLog.w("OxAgentsActivity", "操作失败", t);
        }

        if (SkinEngine.document() != null) return;
        try {
            InputStream in = getAssets().open(ASSET);
            byte[] buf = new byte[in.available()];
            int read = in.read(buf);
            in.close();
            JSONObject all = new JSONObject(new String(buf, 0, read, "UTF-8"));
            String defSkin = org.telegram.ox.OxMode.isModernMaterialEnabled()
                    ? "qingmo-dark" : "qingmo-light";
            JSONObject first = all.optJSONObject(defSkin);
            if (first == null) first = all.optJSONObject("qingmo-light");
            if (first != null) {
                SkinDocument doc = SkinDocument.fromJson(first);
                SkinEngine.setDocument(doc, doc.tokens, doc.isDark());
            }
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("OxAgentsActivity", "解析 JSON 失败", t);
        }
    }
}
