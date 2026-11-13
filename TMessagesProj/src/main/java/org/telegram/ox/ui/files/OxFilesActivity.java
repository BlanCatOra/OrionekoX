package org.telegram.ox.ui.files;

import android.app.Activity;
import android.os.Bundle;
import android.view.ViewGroup;
import android.widget.FrameLayout;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.ui.skin.SkinDocument;
import org.telegram.ox.ui.skin.SkinEngine;

import java.io.InputStream;

/**
 * 设定文件页。设计稿 D1 定稿 7-3。
 *
 * <pre>
 * adb shell am start -n <pkg>/org.telegram.ox.ui.files.OxFilesActivity
 * </pre>
 */
public class OxFilesActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {

    private static final String ASSET = "oxskin/all-skins.json";

    /** 文件列表 View，新建/保存后要刷新。 */
    @Nullable private OxFilesView filesView;
    private String agentId;

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        loadSkinIfNeeded();
        agentId=savedInstanceState==null?getIntent().getStringExtra("agent_id"):savedInstanceState.getString("files.agent");
        if(agentId!=null&&org.telegram.ox.OxAgentStore.loadAgent(agentId)==null)agentId=null;
        if(agentId==null){
            org.telegram.ox.OxAgent active=org.telegram.ox.OxAgentStore.resolveActiveAgent();
            if(active!=null)agentId=active.id;
        }

        OxFilesView view = new OxFilesView(this);
        view.setOnBack(this::finish);
        view.setOnFile(this::openEditor);
        view.setOnChooseAgent(this::chooseAgent);
        // 齿轮 → 设置·记忆子页
        view.setOnMemorySettings(() -> {
            android.content.Intent i = new android.content.Intent(this,
                    org.telegram.ox.ui.settings.OxSettingsSubActivity.class);
            i.putExtra(org.telegram.ox.ui.settings.OxSettingsSubActivity.EXTRA_PAGE,
                    org.telegram.ox.ui.settings.OxSettingsSubActivity.PAGE_MEMORY);
            startActivity(i);
        });
        // 高级设置：生成参数（温度、最大 token）与 Provider 都放这里，
        // 不再塞在 Agent 资料编辑器里（E03）。
        view.setOnAdvancedSettings(() -> {
            android.content.Intent i = new android.content.Intent(this,
                    org.telegram.ox.ui.settings.OxAdvancedPage.class);
            i.putExtra("agent_id", agentId);
            startActivity(i);
        });
        // H-04：工作区说明卡——路径 + 打开目录。
        try {
            view.setWorkspacePath(workspaceDir().getAbsolutePath());
        } catch (Throwable t) {
            view.setWorkspacePath(null);
        }
        view.setOnOpenWorkspace(() -> {
            try {
                java.io.File dir = workspaceDir();
                if (!dir.isDirectory() && !dir.mkdirs()) {
                    org.telegram.ox.ui.component.OxDialog.toast(this,
                            "\u65e0\u6cd5\u6253\u5f00\u5de5\u4f5c\u533a");
                    return;
                }
                org.telegram.ox.ui.component.OxDialog.alert(this,
                        "\u5de5\u4f5c\u533a\u76ee\u5f55",
                        dir.getAbsolutePath() + "\n\n"
                                + "\u7528\u7cfb\u7edf\u6587\u4ef6\u7ba1\u7406\u5668\u6253\u5f00\u8fd9\u4e2a\u8def\u5f84\u5373\u53ef\u7f16\u8f91\u3002");
            } catch (Throwable t) {
                org.telegram.ox.ui.component.OxDialog.toast(this,
                        "\u65e0\u6cd5\u6253\u5f00\u5de5\u4f5c\u533a");
            }
        });
        // 新建文件：要名字，建空文件，刷新
        view.setOnNewFile(() -> newFile(view));
        // 长按删除：先确认，再删，删不掉说明原因。
        view.setOnDeleteFile(this::confirmDelete);
        // 导入：从系统文件选择器挑一个文本文件，复制进工作区。
        view.setOnImportFile(this::importFile);
        this.filesView = view;
        refreshFiles();

        FrameLayout wrap = new FrameLayout(this);
        wrap.addView(view, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        setContentView(wrap);
        // 状态栏留白：页面顶栏原来被状态栏盖住。
        // 用系统给的真实高度，不写死 48dp。
        org.telegram.ox.ui.shell.OxInsets.edgeToEdge(this);
        org.telegram.ox.ui.shell.OxInsets.applyWithIme(wrap);
        // 页面进场：淡入 + 从右侧 16dp 滑入。
        org.telegram.ox.ui.motion.OxMotion.fadeSlideInX(wrap, org.telegram.ox.ui.motion.OxMotion.PAGE_ENTER_DX);

        applySystemBars();
        // 统一页面切换动画（M3 forward/backward）
        org.telegram.ox.ui.motion.OxMotion.applyPageTransition(this);
        if(agentId==null)wrap.post(this::chooseAgent);
    }

    @Override protected void onResume(){super.onResume();if(filesView!=null)refreshFiles();}
    @Override protected void onSaveInstanceState(Bundle state){state.putString("files.agent",agentId);super.onSaveInstanceState(state);}
    private void chooseAgent(){
        java.util.List<org.telegram.ox.OxAgent> agents=org.telegram.ox.OxAgentStore.listAgents();
        if(agents.isEmpty()){org.telegram.ox.ui.component.OxDialog.toast(this, "请先创建一个Agent");return;}
        String[] labels=new String[agents.size()];
        for(int i=0;i<labels.length;i++){
            String name=agents.get(i).name==null||agents.get(i).name.isEmpty()
                    ?agents.get(i).id:agents.get(i).name;
            // 当前归属的 Agent 打上标记，避免用户切完不知道现在属于谁。
            labels[i]=agents.get(i).id.equals(agentId)?name+"（当前）":name;
        }
        org.telegram.ox.ui.component.OxDialog.list(this,labels,which->{
            org.telegram.ox.OxAgent picked=agents.get(which);
            agentId=picked.id;
            refreshFiles();
            String name=picked.name==null||picked.name.isEmpty()?picked.id:picked.name;
            org.telegram.ox.ui.component.OxDialog.toast(this,"已切换到 "+name+" 的设定文件");
        });
    }
    @NonNull private java.io.File workspaceDir() throws java.io.IOException {
        return org.telegram.ox.OxWaifuStore.workspace(agentId);
    }
    private java.io.File workspaceFile(String name)throws java.io.IOException{
        if(name==null||name.isEmpty()||name.contains("/")||name.contains("\\")||name.equals(".")||name.equals(".."))throw new java.io.IOException("请使用当前工作区中的文件名");
        java.io.File base=workspaceDir(),raw=new java.io.File(base,name).getAbsoluteFile(),file=raw.getCanonicalFile();
        if(!base.equals(file.getParentFile())||!raw.equals(file))throw new java.io.IOException("不能打开越界路径或符号链接");return file;
    }

    /** 刷新文件列表。 */
    private void refreshFiles() {
        if (filesView == null) return;
        if(agentId==null){filesView.setNoAgent();return;}
        org.telegram.ox.OxAgent owner=org.telegram.ox.OxAgentStore.loadAgent(agentId);
        if(owner==null){agentId=null;filesView.setNoAgent();return;}
        filesView.setAgentTitle(owner.name==null?owner.id:owner.name);
        java.io.File dir;try{dir=workspaceDir();}catch(Exception error){filesView.setNoAgent();org.telegram.ox.ui.component.OxDialog.toast(this, error.getMessage());return;}
        java.io.File[] all = dir.listFiles();
        java.util.List<String> names = new java.util.ArrayList<>();
        java.util.List<String> sizes = new java.util.ArrayList<>();
        if (all != null) {
            java.util.Arrays.sort(all, (a, b) ->
                    a.getName().compareToIgnoreCase(b.getName()));
            for (java.io.File f : all) {
                if (!f.isFile() || f.getName().equals("waifu.md.new") || f.getName().equals("waifu.md.bak")) continue;
                names.add(f.getName());
                sizes.add(humanSize(f.length()));
            }
        }
        // H-09：状态文案要明确，不含糊。
        //
        // 原来「未创建 · 沿用全局」把两件事塞一起——文件在不在、用谁的设置。
        // 现在只留一个词：「未创建」/ 文件大小 / 「规则有误」。
        String status="\u672a\u521b\u5efa";
        try{
            org.telegram.ox.OxWaifuStore.Snapshot rules=org.telegram.ox.OxWaifuStore.read(agentId);
            if(rules.exists){
                rules.rules();
                status=humanSize(rules.raw.getBytes(java.nio.charset.StandardCharsets.UTF_8).length);
            }
        }catch(Exception invalid){status="\u89c4\u5219\u6709\u8bef \u00b7 \u70b9\u5f00\u4fee\u6b63";}
        int enabledPersona = org.telegram.ox.ui.settings.OxPersonaSettingsPage.countEnabledModules(owner.persona);
        String personaStatus = enabledPersona == 0 ? "\u672a\u542f\u7528" : ("\u5df2\u542f\u7528 " + enabledPersona + " \u7c7b");
        String agentsMdStatus = humanSize((owner.agentsMd == null ? "" : owner.agentsMd)
                .getBytes(java.nio.charset.StandardCharsets.UTF_8).length);
        int memCount = org.telegram.ox.memory.OxMemoryLayers.countActiveNotes(agentId);
        String memoryStatus = memCount + " \u6761";
        filesView.setAgentFiles(names, sizes, status, personaStatus, agentsMdStatus, memoryStatus);
    }

    /** 字节数转可读大小。 */
    @NonNull
    private static String humanSize(long bytes) {
        if (bytes < 1024) return bytes + " B";
        if (bytes < 1024 * 1024) {
            return String.format(java.util.Locale.US, "%.1f KB", bytes / 1024.0);
        }
        return String.format(java.util.Locale.US, "%.1f MB", bytes / (1024.0 * 1024.0));
    }

    /** 新建文件。 */
    private void newFile(@NonNull OxFilesView view) {
        if(agentId==null){chooseAgent();return;}
        // H-07：新建也走底部 sheet——文件名 + 内容一起填，不是先起名再点进去。
        //
        // 原来用 OxDialog.prompt 只问文件名，用户建完点进去才看到单行输入框。
        // 现在一步到位：sheet 里同时有文件名和多行内容框。
        org.telegram.ox.ui.files.OxFileEditorSheet.open(this, "notes.md", "", true,
                (name, content, renamed) -> {
                    if (name == null) return;
                    String n = name.trim();
                    if (n.isEmpty()) return;
                    // 没写扩展名就补 .md
                    n = org.telegram.ox.ui.files.OxFileEditorSheet.ensureMarkdownExtension(n);
                    if(org.telegram.ox.OxWaifuStore.NAME.equalsIgnoreCase(n)){openEditor(org.telegram.ox.OxWaifuStore.NAME);return;}
                    try {
                        java.io.File dir=workspaceDir();if(!dir.isDirectory()&&!dir.mkdirs())throw new java.io.IOException("无法创建工作区");
                        java.io.File f=workspaceFile(n);
                        if (f.exists()) {
                            org.telegram.ox.ui.component.OxDialog.toast(this,
                                    "\u5df2\u5b58\u5728\u540c\u540d\u6587\u4ef6");
                            return;
                        }
                        f.createNewFile();
                        // H-06：内容为空时预填模板，用户能看到结构再改。
                        //
                        // 照 Chatbox 的 Soul 模板做法：结构用 markdown 标题，
                        // 写法提示放 HTML 注释里——用户看到的是骨架，
                        // 注释里有「这里该写什么」。
                        if (content == null || content.trim().isEmpty()) {
                            writeTemplate(f, n);
                        } else {
                            java.io.FileOutputStream out = new java.io.FileOutputStream(f);
                            out.write(content.getBytes("UTF-8"));
                            out.close();
                        }
                        refreshFiles();
                    } catch (Throwable t) {
                        org.telegram.ox.ui.component.OxDialog.toast(this,
                                "\u521b\u5efa\u5931\u8d25\uff1a" + t.getMessage());
                    }
                });
    }

    /**
     * H-06：给新文件写模板。
     *
     * <p>按文件名选模板：AGENTS / TOOLS / MEMORY / 其他。
     * 结构用 markdown 标题，写法提示放 HTML 注释。
     */
    private void writeTemplate(@NonNull java.io.File f, @NonNull String name) {
        String lower = name.toLowerCase(java.util.Locale.ROOT);
        String body;
        if (lower.startsWith("agents")) {
            body = "# AGENTS\n\n"
                    + "<!-- \u8fd9\u4e2a\u6587\u4ef6\u5b9a\u4e49 Agent \u7684\u884c\u4e3a\u89c4\u5219\u3002"
                    + "\u6bcf\u6b21\u5bf9\u8bdd\u5f00\u59cb\u65f6\u52a0\u8f7d\u3002 -->\n\n"
                    + "## \u89d2\u8272\n\n"
                    + "<!-- \u4f8b\uff1a\u4f60\u662f\u4e00\u4e2a\u4e13\u6ce8\u4e8e\u5408\u540c\u5ba1\u9605\u7684\u52a9\u624b\u3002 -->\n\n"
                    + "## \u89c4\u5219\n\n"
                    + "<!-- \u4f8b\uff1a\u5148\u81ea\u5df1\u67e5\u8d44\u6599\u518d\u63d0\u95ee\uff1b"
                    + "\u4e0d\u786e\u5b9a\u7684\u4e8b\u4e0d\u8981\u5f53\u786e\u5b9a\u7684\u8bf4\u3002 -->\n\n"
                    + "## \u8fb9\u754c\n\n"
                    + "<!-- \u4f8b\uff1a\u5bf9\u5916\u53d1\u9001\u3001\u5220\u9664\u3001\u4ed8\u6b3e\u524d\u5148\u786e\u8ba4\u3002 -->\n";
        } else if (lower.startsWith("tools")) {
            body = "# TOOLS\n\n"
                    + "<!-- \u8fd9\u4e2a\u6587\u4ef6\u8bf4\u660e\u8be5\u7528\u54ea\u4e9b\u5de5\u5177\u3001"
                    + "\u4ec0\u4e48\u65f6\u5019\u7528\u3002 -->\n\n"
                    + "## \u53ef\u7528\u5de5\u5177\n\n"
                    + "<!-- \u4f8b\uff1a\u8bfb\u6587\u4ef6\u7528 read_file\uff0c"
                    + "\u6267\u884c\u547d\u4ee4\u7528 shell\u3002 -->\n\n"
                    + "## \u4f7f\u7528\u7ea6\u675f\n\n"
                    + "<!-- \u4f8b\uff1a\u53ea\u8bfb\u5de5\u5177\u53ef\u4ee5\u76f4\u63a5\u8dd1\uff0c"
                    + "\u5199\u5165\u7c7b\u5148\u95ee\u3002 -->\n";
        } else if (lower.startsWith("memory")) {
            body = "# MEMORY\n\n"
                    + "<!-- \u8fd9\u4e2a\u6587\u4ef6\u5b58\u957f\u671f\u8bb0\u5fc6\u3002"
                    + "\u6bcf\u6761\u4e00\u884c\uff0c\u5e26\u65e5\u671f\u3002 -->\n\n"
                    + "## \u4e8b\u5b9e\n\n"
                    + "<!-- \u4f8b\uff1a2026-11-11 \u7528\u6237\u504f\u597d\u7b80\u6d01\u56de\u7b54\u3002 -->\n";
        } else {
            body = "# " + name.replace(".md", "").replace(".MD", "") + "\n\n"
                    + "<!-- \u5728\u8fd9\u91cc\u5199\u5185\u5bb9\u3002"
                    + "\u8fd9\u4e2a\u6587\u4ef6\u4f1a\u88ab\u6ce8\u5165\u5230 Agent \u7684\u4e0a\u4e0b\u6587\u3002 -->\n";
        }
        try (java.io.FileOutputStream fos = new java.io.FileOutputStream(f)) {
            fos.write(body.getBytes(java.nio.charset.StandardCharsets.UTF_8));
        } catch (Throwable t) {
            // 写模板失败不影响文件本身，用户还能手写。
        }
    }

    /** 打开编辑器。 */
    /**
     * 删除文件：先确认，再删。
     *
     * <p>删除不可撤销，所以必须二次确认。删失败要说清原因（权限、
     * 文件不存在、目录非空），不能静默什么都不发生。
     */
    private void confirmDelete(@NonNull String name) {
        if ("人设与性格".equals(name) || "AGENTS.md".equals(name)
                || "长期记忆 (memory.md)".equals(name)
                || org.telegram.ox.OxWaifuStore.NAME.equals(name)) {
            org.telegram.ox.ui.component.OxDialog.toast(this, "内置核心设定项不可直接删除文件，请点开后编辑或清空");
            return;
        }
        if (agentId == null) {
            org.telegram.ox.ui.component.OxDialog.toast(this, "先选一个 Agent");
            return;
        }
        org.telegram.ox.ui.component.OxDialog.confirm(this, "删除文件",
                "确定删除「" + name + "」？这个操作不能撤销。",
                "删除", () -> {
                    try {
                        java.io.File f = org.telegram.ox.OxAgentStore
                                .resolveWorkspace(agentId, name);
                        if (!f.exists()) {
                            org.telegram.ox.ui.component.OxDialog.toast(this, "文件已不存在");
                        } else if (!f.delete()) {
                            org.telegram.ox.ui.component.OxDialog.toast(this, "删除失败：文件可能被占用或没有权限");
                        } else {
                            org.telegram.ox.ui.component.OxDialog.toast(this, "已删除 " + name);
                        }
                    } catch (Throwable t) {
                        org.telegram.ox.ui.component.OxDialog.toast(this, "删除失败：" + t.getMessage());
                    }
                    refreshFiles();
                });
    }

    /** 导入文件：系统选择器挑一个文件，复制进工作区。 */
    private void importFile() {
        if (agentId == null) {
            org.telegram.ox.ui.component.OxDialog.toast(this, "先选一个 Agent");
            return;
        }
        android.content.Intent i = new android.content.Intent(
                android.content.Intent.ACTION_OPEN_DOCUMENT);
        i.addCategory(android.content.Intent.CATEGORY_OPENABLE);
        i.setType("*/*");
        try {
            startActivityForResult(i, REQ_IMPORT);
        } catch (Throwable t) {
            org.telegram.ox.ui.component.OxDialog.toast(this, "没有可用的文件选择器");
        }
    }

    private static final int REQ_IMPORT = 0x0F11;

    @Override
    protected void onActivityResult(int requestCode, int resultCode, @Nullable android.content.Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode != REQ_IMPORT || resultCode != RESULT_OK || data == null) return;
        android.net.Uri uri = data.getData();
        if (uri == null || agentId == null) return;
        try {
            String name = displayName(uri);
            java.io.File target = org.telegram.ox.OxAgentStore.resolveWorkspace(agentId, name);
            // 同名不覆盖：加序号，避免用户以为导入成功却丢了原文件。
            target = uniqueTarget(target);
            try (java.io.InputStream in = getContentResolver().openInputStream(uri);
                 java.io.FileOutputStream out = new java.io.FileOutputStream(target)) {
                if (in == null) {
                    org.telegram.ox.ui.component.OxDialog.toast(this, "无法读取所选文件");
                    return;
                }
                byte[] buf = new byte[8192];
                int n;
                while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
            }
            org.telegram.ox.ui.component.OxDialog.toast(this, "已导入 " + target.getName());
            refreshFiles();
        } catch (Throwable t) {
            org.telegram.ox.ui.component.OxDialog.toast(this, "导入失败：" + t.getMessage());
        }
    }

    /** 从 URI 取显示名；取不到就用时间戳。 */
    @NonNull
    private String displayName(@NonNull android.net.Uri uri) {
        try (android.database.Cursor c = getContentResolver().query(uri, null, null, null, null)) {
            if (c != null && c.moveToFirst()) {
                int index = c.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME);
                if (index >= 0) {
                    String name = c.getString(index);
                    if (name != null && !name.trim().isEmpty()) {
                        // 只留文件名，防止 URI 里带路径分隔符。
                        return name.substring(name.lastIndexOf('/') + 1);
                    }
                }
            }
        } catch (Throwable ignored) {
        }
        return "imported-" + System.currentTimeMillis() + ".txt";
    }

    /** 同名时加序号，不覆盖已有文件。 */
    @NonNull
    private java.io.File uniqueTarget(@NonNull java.io.File target) {
        if (!target.exists()) return target;
        String name = target.getName();
        int dot = name.lastIndexOf('.');
        String base = dot > 0 ? name.substring(0, dot) : name;
        String ext = dot > 0 ? name.substring(dot) : "";
        for (int i = 2; i < 1000; i++) {
            java.io.File next = new java.io.File(target.getParentFile(), base + "-" + i + ext);
            if (!next.exists()) return next;
        }
        return target;
    }

    private void openEditor(@NonNull String name) {
        if(agentId==null){chooseAgent();return;}
        if("人设与性格".equals(name)){
            android.content.Intent i=new android.content.Intent(this,org.telegram.ox.ui.settings.OxSettingsSubActivity.class);
            i.putExtra(org.telegram.ox.ui.settings.OxSettingsSubActivity.EXTRA_PAGE,
                    org.telegram.ox.ui.settings.OxSettingsSubActivity.PAGE_PERSONA);
            i.putExtra("agent_id",agentId);
            startActivity(i);
            return;
        }
        if("长期记忆 (memory.md)".equals(name)){
            startActivity(new android.content.Intent(this,org.telegram.ox.ui.memory.OxMemoryActivity.class)
                    .putExtra("agent_id",agentId));
            return;
        }
        if("AGENTS.md".equals(name)){
            final org.telegram.ox.OxAgent owner=org.telegram.ox.OxAgentStore.loadAgent(agentId);
            if(owner==null)return;
            String cur=owner.agentsMd==null?"":owner.agentsMd;
            org.telegram.ox.ui.files.OxFileEditorSheet.open(this,"AGENTS.md",cur,false,
                    (newName,newContent,renamed)->{
                        owner.agentsMd=newContent==null?"":newContent;
                        org.telegram.ox.OxAgentStore.saveAgent(owner);
                        org.telegram.ox.ui.component.OxDialog.toast(this,"已保存 AGENTS.md");
                        refreshFiles();
                    });
            return;
        }
        if(org.telegram.ox.OxWaifuStore.NAME.equals(name)){startActivity(new android.content.Intent(this,OxWaifuActivity.class).putExtra("agent_id",agentId));return;}
        final java.io.File f;
        String content = "";
        try {
            f=workspaceFile(name);
            if(f.length()>1024*1024)throw new java.io.IOException("文件超过1MB，请用外部编辑器打开");
            if (f.exists()) {
                byte[] buf = new byte[(int) f.length()];
                java.io.FileInputStream in = new java.io.FileInputStream(f);
                int off = 0;
                while (off < buf.length) {
                    int r = in.read(buf, off, buf.length - off);
                    if (r < 0) break;
                    off += r;
                }
                in.close();
                content = new String(buf, 0, off, "UTF-8");
            }
        } catch (Throwable t) {
            org.telegram.ox.ui.component.OxDialog.toast(this, 
                    "\u8bfb\u53d6\u5931\u8d25\uff1a" + t.getMessage());
            return;
        }
        // H-07：改用底部 sheet 多行编辑器，不再用单行 prompt。
        //
        // 原来用 OxDialog.prompt——那是单行输入框，用户点进去看到的是
        // 一条横线，markdown 结构全挤在一起。现在换成 OxFileEditorSheet：
        // 多行 + 等宽字体 + 文件名可改（重命名入口）。
        final String initial = content;
        org.telegram.ox.ui.files.OxFileEditorSheet.open(this, name, initial, false,
                (newName, newContent, renamed) -> {
                    try {
                        java.io.File target = f;
                        if (renamed) {
                            // 重命名：写到新文件，删掉旧的
                            target = workspaceFile(newName);
                            if (target.exists() && !target.equals(f)) {
                                org.telegram.ox.ui.component.OxDialog.toast(this,
                                        "\u5df2\u5b58\u5728\u540c\u540d\u6587\u4ef6");
                                return;
                            }
                        }
                        java.io.FileOutputStream out = new java.io.FileOutputStream(target);
                        out.write(newContent.getBytes("UTF-8"));
                        out.close();
                        if (renamed && !target.equals(f) && f.exists()) {
                            f.delete();
                        }
                        refreshFiles();
                        org.telegram.ox.ui.component.OxDialog.toast(this,
                                renamed ? "\u5df2\u4fdd\u5b58\u5e76\u91cd\u547d\u540d" : "\u5df2\u4fdd\u5b58");
                    } catch (Throwable t) {
                        org.telegram.ox.ui.component.OxDialog.toast(this,
                                "\u4fdd\u5b58\u5931\u8d25\uff1a" + t.getMessage());
                    }
                });
    }

    private void applySystemBars() {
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
        org.telegram.ox.OxLog.ignorable("OxFilesActivity", "低版本系统不支持该 API", t);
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
        org.telegram.ox.OxLog.w("OxFilesActivity", "操作失败", t);
        }

        if (SkinEngine.document() != null) return;
        try {
            InputStream in = getAssets().open(ASSET);
            byte[] buf = new byte[in.available()];
            int read = in.read(buf);
            in.close();
            JSONObject all = new JSONObject(new String(buf, 0, read, "UTF-8"));
            JSONObject first = all.optJSONObject("qingmo-light");
            if (first != null) {
                SkinDocument doc = SkinDocument.fromJson(first);
                SkinEngine.setDocument(doc, doc.tokens, doc.isDark());
            }
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("OxFilesActivity", "解析 JSON 失败", t);
        }
    }
}
