package org.telegram.ox.ui.settings;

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
 * 设置页。设计稿 D1 定稿 4-1。
 *
 * <pre>
 * adb shell am start -n <pkg>/org.telegram.ox.ui.settings.OxSettingsActivity
 * </pre>
 *
 * <p>皮肤编辑器是独立页面 {@code OxSkinEditorActivity}，不在这里做 tab。
 */
public class OxSettingsActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {

    /** 选头像的请求码。 */
    private static final int REQ_AVATAR = 0x0A71;

    private static final String ASSET = "oxskin/all-skins.json";

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        loadSkinIfNeeded(this);

        OxSettingsView view = new OxSettingsView(this);
        view.setOnBack(this::finish);
        view.setOnRowClick((groupId, rowId, label) -> onRowClick(view, rowId, label));
        view.setOnFooterClick((index, title) -> showFooter(index, title));
        // 子页组：终端 / 记忆 / 对话 / 外观，点标题进独立子页。
        view.setOnGroupClick((index, title) -> openSubPage(index));

        FrameLayout wrap = new org.telegram.ox.ui.shell.OxMaterialScene(this, "settings");
        wrap.addView(view, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        setContentView(wrap);
        // 状态栏留白：页面顶栏原来被状态栏盖住。
        // 用系统给的真实高度，不写死 48dp。
        org.telegram.ox.ui.shell.OxInsets.edgeToEdge(this);
        org.telegram.ox.ui.shell.OxInsets.applyTop(wrap);
        // 页面进场：淡入 + 从右侧 16dp 滑入。
        org.telegram.ox.ui.motion.OxMotion.fadeSlideInX(wrap, org.telegram.ox.ui.motion.OxMotion.PAGE_ENTER_DX);

        applySystemBars();
        // 统一页面切换动画（M3 forward/backward）
        org.telegram.ox.ui.motion.OxMotion.applyPageTransition(this);
    }

    /**
     * 状态栏和导航栏跟皮肤走，图标改深色。
     *
     * <p>必须在 {@code setContentView} 之后调：那之前 DecorView 还没建，
     * {@code getInsetsController()} 会返回 null。
     */
    /**
     * 弹深色风格选择器。
     *
     * <p>选完立刻生效，刷新设置页和系统栏配色。
     */
    private void showDarkStylePicker(@NonNull OxSettingsView view) {
        org.telegram.ox.ui.skin.DarkStyle current =
                org.telegram.ox.ui.skin.SkinSwitcher.getStyle(this);
        org.telegram.ox.ui.skin.DarkStylePicker.show(this, current, style -> {
            boolean ok = org.telegram.ox.ui.skin.SkinSwitcher.applyStyle(this, style);
            if (!ok) {
                org.telegram.ox.ui.component.OxDialog.toast(this, "\u5207\u6362\u5931\u8d25");
                return;
            }
            view.onSkinChanged();
            applySystemBars();
        });
    }

    /**
     * 底部三个声明的全文。
     *
     * <p>用 OxDialog 画，跟 OxUI 同一套样式。
     */
    /** 完整版本信息。用 L4 告知。 */
    private void showVersionInfo() {
        String name = org.telegram.ox.OxMode.versionName();
        int code = org.telegram.ox.OxMode.versionCode();
        String body = "版本名：" + name
                + "\n版本号：" + code
                + "\n包名：" + getPackageName()
                + "\n架构：" + android.os.Build.SUPPORTED_ABIS[0];
        org.telegram.ox.ui.component.OxDialog.alert(this, "版本信息", body);
    }

    /** 开源许可全文。用 L3 全屏覆盖，可滚动。 */
    private void showLicense() {
        String body = licenseText();
        android.widget.TextView tv = new android.widget.TextView(this);
        tv.setText(body);
        tv.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 13f);
        tv.setLineSpacing(0, 1.45f);
        tv.setIncludeFontPadding(false);
        org.telegram.ox.ui.component.OxDialog.fullScreen(this, "\u5f00\u6e90\u534f\u8bae", tv, "关闭", null);
    }

    /**
     * 许可页正文。
     *
     * <p>按「本项目许可 → 各组件」排列，每段前一行说明，后面接完整原文。
     * 许可全文内置在 assets 里，离线可读。
     */
    private String licenseText() {
        StringBuilder sb = new StringBuilder();
        sb.append("OrionekoX 采用 GNU GPL 第 3 版（或任何更新版本）授权。\n");
        sb.append("你可以自由使用、修改、再分发，但再分发时必须同样开源，");
        sb.append("并保留版权与许可声明。\n");
        sb.append("完整源码：github.com/BlanCatOra/OrionekoX\n");

        appendLicense(sb, "GNU GPL 第 3 版全文", "GPL-3.0.txt");
        appendLicense(sb, "PRoot · GPL-2.0-or-later\n终端里的用户态 chroot", "proot.txt");
        appendLicense(sb, "talloc · LGPL-3.0-or-later\nPRoot 使用的内存分配器", "talloc.txt");
        appendLicense(sb, "libandroid-shmem · BSD-3-Clause\nAndroid 上的 System V 共享内存", "libandroid-shmem.txt");
        appendLicense(sb, "libvterm · MIT\n终端仿真内核（liboxterminal）", "libvterm.txt");
        appendLicense(sb, "AndroidX · Apache-2.0\ncore / customview / exifinterface / appcompat", "androidx.txt");
        sb.append("\n\nAndroidX RecyclerView\n\n本项目内置一份修改过的 AndroidX ");
        sb.append("RecyclerView 源码（Apache-2.0），消息列表依赖这些修改。");
        sb.append("\n\nGoogle Play Services Vision\n\nui_ocr 工具使用设备端文字识别，");
        sb.append("属 Google 的服务条款范围。");
        return sb.toString();
    }

    /** 往许可页追加一段：标题 + 说明 + 全文。 */
    private void appendLicense(StringBuilder sb, String title, String asset) {
        sb.append("\n\n────────────────\n\n");
        sb.append(title).append("\n\n");
        sb.append(licenseAsset(asset));
    }
    private String licenseAsset(String name) {
        try (java.io.InputStream input = getAssets().open("oxlicenses/" + name);
             java.io.ByteArrayOutputStream output = new java.io.ByteArrayOutputStream()) {
            byte[] buffer = new byte[4096]; int size;
            while ((size = input.read(buffer)) != -1) output.write(buffer, 0, size);
            return output.toString("UTF-8");
        } catch (java.io.IOException error) {
            return "内置许可文本暂时无法读取，请在项目仓库中查看 " + name + "。";
        }
    }

    /** 打开代码仓库。 */
    private void openRepo() {
        try {
            android.content.Intent i = new android.content.Intent(
                    android.content.Intent.ACTION_VIEW,
                    android.net.Uri.parse("https://github.com/BlanCatOra/OrionekoX"));
            startActivity(i);
        } catch (Throwable t) {
            org.telegram.ox.ui.component.OxDialog.alert(this, "\u65e0\u6cd5\u6253\u5f00\u6d4f\u89c8\u5668",
                    "仓库地址：github.com/BlanCatOra/OrionekoX");
        }
    }

    private void showFooter(int index, @NonNull String title) {
        String body;
        switch (index) {
            case 0:
                body = "\u672c\u8f6f\u4ef6\u7684\u754c\u9762\u4ee3\u7801\u3001\u4ea4\u4e92\u903b\u8f91"
                        + "\u548c\u6587\u6863\u7531 AI \u7f16\u5199\u3002"
                        + "\u4eba\u5de5\u8d1f\u8d23\u9700\u6c42\u3001\u5ba1\u67e5\u548c\u9a8c\u6536\u3002\n\n"
                        + "AI \u751f\u6210\u7684\u4ee3\u7801\u53ef\u80fd\u5b58\u5728\u758f\u6f0f\u6216"
                        + "\u4e0d\u5408\u7406\u7684\u5b9e\u73b0\u3002\u4f7f\u7528\u524d\u8bf7\u81ea\u884c"
                        + "\u8bc4\u4f30\u98ce\u9669\u3002";
                break;
            case 1:
                body = licenseText();
                break;
            default:
                body = "\u672c\u8f6f\u4ef6\u6309\u300c\u73b0\u72b6\u300d\u63d0\u4f9b\uff0c"
                        + "\u4e0d\u63d0\u4f9b\u4efb\u4f55\u5f62\u5f0f\u7684\u62c5\u4fdd\u3002\n\n"
                        + "\u4f7f\u7528\u672c\u8f6f\u4ef6\u4ea7\u751f\u7684\u4efb\u4f55\u540e\u679c"
                        + "\uff0c\u5305\u62ec\u4f46\u4e0d\u9650\u4e8e\u6570\u636e\u4e22\u5931\u3001"
                        + "\u8bbe\u5907\u635f\u574f\u3001\u4e1a\u52a1\u4e2d\u65ad\uff0c"
                        + "\u7531\u4f7f\u7528\u8005\u81ea\u884c\u627f\u62c5\u3002\n\n"
                        + "\u4f7f\u7528\u524d\u8bf7\u5148\u5907\u4efd\u91cd\u8981\u6570\u636e\u3002";
                break;
        }
        // 法律声明是长文本，用 L3 全屏覆盖，可滚动。
        android.widget.TextView tv = new android.widget.TextView(this);
        tv.setText(body);
        tv.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 13f);
        tv.setLineSpacing(0, 1.45f);
        tv.setIncludeFontPadding(false);
        org.telegram.ox.ui.component.OxDialog.fullScreen(this, title, tv, "关闭", null);
    }

    /**
     * 点设置里的某一行。
     *
     * <p>能改的当场改，改完刷新那一行的值。不能改的给一句提示，
     * 不装作能改。
     */
    /**
     * 打开设置子页。
     *
     * <p>索引与 {@link OxSettingsView} 里的 GROUP_TITLES 一一对应：
     * 0 账户（折叠）/ 1 外观 / 2 对话 / 3 记忆 / 4 隐私（折叠）/ 5 关于（折叠）。
     */
    private void openSubPage(int index) {
        String page;
        switch (index) {
            case 1: page = OxSettingsSubActivity.PAGE_LOOK; break;
            case 2: page = OxSettingsSubActivity.PAGE_CHAT; break;
            case 3: page = OxSettingsSubActivity.PAGE_MEMORY; break;
            default: page = OxSettingsSubActivity.PAGE_TERMINAL; break;
        }
        android.content.Intent i = new android.content.Intent(this,
                OxSettingsSubActivity.class);
        i.putExtra(OxSettingsSubActivity.EXTRA_PAGE, page);
        startActivity(i);
    }

    /**
     * 重跑引导程序。
     *
     * <p>清掉「已完成」标记和界面选择，然后从设置页跳到 OxUI 引导第 1 页。
     * 不清界面选择的话，引导会以为已经选过 UI，直接跳到配置页。
     */
    private void restartOnboarding() {
        org.telegram.ox.OxMode.setOnboardingDone(false);
        org.telegram.ox.OxMode.setOnboardingTeleUi(false);
        android.content.Intent i = new android.content.Intent(this,
                org.telegram.ox.ui.onboarding.OxOnboardingOxActivity.class);
        i.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK
                | android.content.Intent.FLAG_ACTIVITY_CLEAR_TOP);
        startActivity(i);
        finish();
    }

    private void onRowClick(@NonNull OxSettingsView view,
                            @NonNull String rowId, @NonNull String label) {
        switch (rowId) {
            case "nickname":
                // 「昵称与头像」要真的能改两样。原来只弹昵称输入框，
                // 头像根本没有入口（O01 实测）。
                pickProfileAction(view);
                break;
            case "skin":
                startActivity(new android.content.Intent(this,
                        org.telegram.ox.ui.settings.OxSkinEditorActivity.class));
                break;
            case "tune":
                startActivity(new android.content.Intent(this,
                        org.telegram.ox.ui.settings.OxTuneActivity.class));
                break;
            case "darkstyle":
                showDarkStylePicker(view);
                break;
            case "memswitch":
                org.telegram.ox.OxMode.setMemoryOn(!org.telegram.ox.OxMode.isMemoryOn());
                view.refreshValues();
                break;
            case "localmode":
                // 纯本地应用没有可切的云端，这一行只做说明，不跳转。
                // 原来跳到界面调节页，跟「本地模式」毫无关系（O02）。
                org.telegram.ox.ui.component.OxDialog.alert(this,
                        "\u672c\u5730\u8fd0\u884c",
                        "\u6240\u6709 Agent\u3001\u5bf9\u8bdd\u3001\u5de5\u4f5c\u533a\u4e0e"
                                + "\u8bb0\u5fc6\u90fd\u5b58\u5728\u8fd9\u53f0\u8bbe\u5907\u4e0a\uff0c"
                                + "\u4e0d\u4f1a\u4e0a\u4f20\u5230\u4efb\u4f55\u670d\u52a1\u5668\u3002");
                break;
            case "privmode":
                startActivity(new android.content.Intent(this,
                        org.telegram.ox.ui.settings.OxTuneActivity.class));
                break;
            // ---------- 工具 ----------
            case "mcp":
                startActivity(new android.content.Intent(this,
                        org.telegram.ox.ui.settings.OxMcpPage.class));
                break;
            case "workflow":
                startActivity(new android.content.Intent(this,
                        org.telegram.ox.ui.settings.OxWorkflowPage.class));
                break;
            case "skills":
                startActivity(new android.content.Intent(this,
                        org.telegram.ox.ui.settings.OxSkillsPage.class));
                break;
            case "workspace":
                startActivity(new android.content.Intent(this,
                        org.telegram.ox.ui.settings.OxWorkspacePage.class));
                break;
            case "group":
                startActivity(new android.content.Intent(this,
                        org.telegram.ox.ui.agents.OxGroupPage.class));
                break;
            case "toolpolicy":
                startActivity(new android.content.Intent(this,
                        org.telegram.ox.ui.settings.OxToolsPage.class));
                break;
            case "backup":
                startActivity(new android.content.Intent(this,
                        org.telegram.ox.ui.settings.OxBackupPage.class));
                break;
            // ---------- 关于 ----------
            case "version":
                showVersionInfo();
                break;
            case "license":
                showLicense();
                break;
            case "repo":
                openRepo();
                break;
            case "onboarding":
                restartOnboarding();
                break;
            default:
                org.telegram.ox.ui.component.OxDialog.toast(this, label + "\uff1a\u8fd9\u4e00\u9879\u8fd8\u5728\u5f00\u53d1\u4e2d");
                break;
        }
    }

    /**
     * 「昵称与头像」的入口：先问改哪个。
     *
     * <p>两项都能改，所以不能直接弹昵称框——用户点进来想换头像会找不到。
     */
    private void pickProfileAction(@NonNull OxSettingsView view) {
        String[] labels = {"改昵称", "换头像", "清除头像"};
        org.telegram.ox.ui.component.OxDialog.list(this, labels, which -> {
            if (which == 0) {
                editNickname(view);
            } else if (which == 1) {
                pickAvatar();
            } else if (which == 2) {
                org.telegram.ox.OxMode.setAvatarPath("");
                view.refreshValues();
            }
        });
    }

    /** 打开系统相册选头像。 */
    private void pickAvatar() {
        try {
            android.content.Intent i = new android.content.Intent(
                    android.content.Intent.ACTION_PICK);
            i.setType("image/*");
            startActivityForResult(i, REQ_AVATAR);
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxSettings", "打开相册失败", t);
            org.telegram.ox.ui.component.OxDialog.toast(this, "打不开相册");
        }
    }

    @Override
    protected void onActivityResult(int req, int result, @Nullable android.content.Intent data) {
        super.onActivityResult(req, result, data);
        if (req != REQ_AVATAR || result != RESULT_OK || data == null) return;
        android.net.Uri uri = data.getData();
        if (uri == null) return;
        // 复制到应用私有目录：相册给的 URI 是临时的，重启后就读不到了。
        java.io.File dir = new java.io.File(getFilesDir(), "oxavatar");
        if (!dir.exists() && !dir.mkdirs()) {
            org.telegram.ox.ui.component.OxDialog.toast(this, "建不了头像目录");
            return;
        }
        java.io.File out = new java.io.File(dir, "avatar.jpg");
        try (java.io.InputStream in = getContentResolver().openInputStream(uri);
             java.io.FileOutputStream fos = new java.io.FileOutputStream(out)) {
            if (in == null) return;
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) > 0) fos.write(buf, 0, n);
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxSettings", "保存头像失败", t);
            org.telegram.ox.ui.component.OxDialog.toast(this, "保存失败：" + t.getMessage());
            return;
        }
        org.telegram.ox.OxMode.setAvatarPath(out.getAbsolutePath());
        org.telegram.ox.ui.component.OxDialog.toast(this, "头像已更新");
        recreate();
    }

    /**
     * 改昵称。
     *
     * <p>用设计稿 7-2 的弹窗样式，不用系统 AlertDialog。
     */
    private void editNickname(@NonNull OxSettingsView view) {
        org.telegram.ox.ui.component.OxDialog.prompt(
                this,
                "\u6635\u79f0",
                org.telegram.ox.OxMode.getNickname(),
                text -> {
                    org.telegram.ox.OxMode.setNickname(text);
                    view.refreshValues();
                });
    }

    private void applySystemBars() {
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            org.telegram.ox.ui.shell.OxMaterialScene.styleSystemBars(this, org.telegram.ox.ui.skin.SkinEngine.isDark());
            return;
        }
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
            org.telegram.ox.OxLog.ignorable("OxSettingsActivity", "低版本系统不支持该 API", t);
            // 拿不到就算了，只是图标颜色
        }
    }

    /**
     * 加载皮肤。
     *
     * <p>顺序：用户存的当前皮肤 → 引擎里已有的 → 默认预设。
     * 原来直接读 qingmo-light，用户选了深色风格重启就回浅色。
     */
    public static void loadSkinIfNeeded(@NonNull android.content.Context context) {
        // 1. 用户存过的当前皮肤
        try {
            org.telegram.ox.ui.skin.SkinStore store =
                    new org.telegram.ox.ui.skin.SkinStore(context.getFilesDir());
            SkinDocument saved = store.loadCurrent(SkinDocument.TARGET_OXUI);
            if (saved != null) {
                SkinEngine.setDocument(saved, saved.tokens, saved.isDark());
                return;
            }
        } catch (Throwable t) {
        org.telegram.ox.OxLog.w("OxSettingsActivity", "操作失败", t);
        }

        // 2. 引擎里已经有就直接用
        if (SkinEngine.document() != null) return;

        // 3. 兜底：默认预设
        try {
            InputStream in = context.getAssets().open(ASSET);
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
        org.telegram.ox.OxLog.e("OxSettingsActivity", "解析 JSON 失败", t);
        }
    }
}
