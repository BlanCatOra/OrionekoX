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
    private static final int REQ_CROP = 0x0A72;
    /** 供 onActivityResult 与身份变更事件刷新用。 */
    private OxSettingsView currentView;
    /** M3.5：本机昵称/头像在别处被改时，这一页也要跟上。 */
    private final org.telegram.ox.OxIdentityEvents.Listener identityListener = change -> {
        if (change.agentId != null) return;
        runOnUiThread(() -> {
            if (isFinishing() || isDestroyed() || currentView == null) return;
            currentView.refreshValues();
        });
    };

    private static final String ASSET = "oxskin/all-skins.json";

    @Override
    protected void onDestroy() {
        org.telegram.ox.OxIdentityEvents.removeListener(identityListener);
        super.onDestroy();
    }

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        org.telegram.ox.OxIdentityEvents.addListener(identityListener);
        super.onCreate(savedInstanceState);
        loadSkinIfNeeded(this);

        OxSettingsView view = new OxSettingsView(this);
        // G-03：点头像弹换头像的五选项（改昵称 / 相册 / Emoji / URL / 恢复默认）。
        view.setOnAvatarClick(() -> pickProfileAction(view));
        currentView = view;
        view.setOnBack(this::finish);
        view.setOnRowClick((groupId, rowId, label) -> onRowClick(view, rowId, label));
        // M5.15：搜索条打开设置内搜索（结果直接跳对应的设置项）。
        view.setOnSearch(this::showSettingsSearch);
        view.setOnFooterClick((index, title) -> showFooter(index, title));
        // 子页组：终端 / 记忆 / 对话 / 外观，点标题进独立子页。
        view.setOnGroupClick((index, title) -> openSubPage(index));
        // LB13：点环上的点切皮肤。
        view.setOnPickSkin(style -> applyStyleFromRing(view, style));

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
    /** LB13：点环切皮肤。走和选择器同一条 SkinSwitcher 路径。 */
    private void applyStyleFromRing(@NonNull OxSettingsView view,
                                    @NonNull org.telegram.ox.ui.skin.DarkStyle style) {
        boolean ok = org.telegram.ox.ui.skin.SkinSwitcher.applyStyle(this, style);
        if (!ok) {
            org.telegram.ox.ui.component.OxDialog.toast(this, "\u5207\u6362\u5931\u8d25");
            return;
        }
        view.onSkinChanged();
        applySystemBars();
    }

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
            // LB13：环形跟着转到新皮肤的位置。
            //
            // 环上每一格对应一个内置皮肤，转过去就是「切到那个」的视觉
            // 反馈。用 ordinal 当索引，跟 DarkStyle 的顺序一致。
            view.spinRingTo(style.ordinal());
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
    /**
     * G-13：开源许可页——AGPL-3.0 全文 + 依赖库列表。
     *
     * <p>和法律许可页分开：那个讲「我们承诺什么」，这个讲「用了谁的代码、
     * 各自什么许可」。同样是底部弹层。
     */
    private void showOssLicenses() {
        StringBuilder sb = new StringBuilder();
        sb.append("OrionekoX 采用 GNU Affero General Public License v3.0（或任何更新版本）授权。\n");
        sb.append("你可以自由使用、修改、再分发，但再分发时必须同样开源，并保留版权与许可声明。\n");
        sb.append("AGPL 第 13 条：如果把本软件作为网络服务提供给别人用，必须提供对应完整源码。\n\n");
        sb.append("完整源码：github.com/BlanCatOra/OrionekoX\n\n");

        // 2026-11-11：组件清单按用户定稿简化——只列「名称（许可）」，
        appendLicense(sb, "AGPL-3.0-or-later（本软件）", "AGPL-3.0.txt");
        appendLicense(sb, "PRoot（GPL-2.0-or-later）", "proot.txt");
        appendLicense(sb, "talloc（LGPL-3.0-or-later）", "talloc.txt");
        appendLicense(sb, "libandroid-shmem（BSD-3-Clause）", "libandroid-shmem.txt");
        appendLicense(sb, "libvterm（MIT）", "libvterm.txt");
        appendLicense(sb, "AndroidX（Apache-2.0）", "androidx.txt");
        // 2026-11-12：补字体与 PRoot 源码要约。
        //
        // 字体：OFL-1.1 §1 要求每份副本附版权声明与许可。
        // PRoot：GPL-2.0 §3 要求分发二进制时附源码或书面要约。
        appendLicense(sb, "字体：Crimson Pro / DM Sans（OFL-1.1）", "OFL-1.1.txt");
        appendLicense(sb, "PRoot 源码获取要约（GPL-2.0 §3）", "proot-SOURCE-OFFER.md");

        android.widget.TextView tv = new android.widget.TextView(this);
        tv.setText(sb.toString());
        tv.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 13f);
        tv.setLineSpacing(0, 1.45f);
        tv.setIncludeFontPadding(false);
        int pad = (int) (20 * getResources().getDisplayMetrics().density);
        tv.setPadding(pad, 0, pad, 0);

        org.telegram.ox.ui.component.OxDialog.sheetContent(this,
                "\u5f00\u6e90\u534f\u8bae", tv, "\u5173\u95ed", null);
    }

    /**
     * G-13：检查更新。
     *
     * <p>当前版本从 BuildConfig 读，最新版本查 GitHub Releases API。
     * 网络失败时给明确提示，不假装成功。
     */
    /**
     * M5.8：真实检查更新。
     *
     * <p>四态：进行中（进度弹窗）/ 可更新 / 已是最新 / 失败（带原因）。
     * 版本号取实际安装信息；失败时把「打开发布页」作为可操作项，而不是一句「检查失败」。
     */
    private void checkForUpdates() {
        final String current = org.telegram.ox.OxMode.versionName();
        final Runnable close = org.telegram.ox.ui.component.OxDialog.progress(
                this, "正在检查更新…");
        new Thread(() -> {
            final org.telegram.ox.OxUpdateChecker.Result result =
                    org.telegram.ox.OxUpdateChecker.fetch(current);
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) return;
                close.run();
                String title;
                switch (result.state) {
                    case UPDATE_AVAILABLE: title = "发现新版本"; break;
                    case UP_TO_DATE: title = "已是最新"; break;
                    default: title = "检查更新失败"; break;
                }
                org.telegram.ox.ui.component.OxDialog.confirm(this, title, result.message,
                        "打开发布页", () -> {
                            try {
                                startActivity(new android.content.Intent(
                                        android.content.Intent.ACTION_VIEW,
                                        android.net.Uri.parse(result.pageUrl)));
                            } catch (Throwable t) {
                                org.telegram.ox.ui.component.OxDialog.toast(this, "没有可用的浏览器");
                            }
                        }, true);
            });
        }, "ox-update-check").start();
    }

    private void showLicense() {
        android.widget.LinearLayout content = new android.widget.LinearLayout(this);
        content.setOrientation(android.widget.LinearLayout.VERTICAL);
        int pad = (int) (20 * getResources().getDisplayMetrics().density);
        content.setPadding(pad, 0, pad, 0);

        // 2026-11-11：删掉顶部「人话版·不构成法律文件」标签。
        //
        // 用户定稿：「【顶部标签】（不放标签）」。
        // 这行标签占了 10dp + 一行 11sp 的高度，信息量为零——
        // 正文最后一句已经写了「本页为人话版，不构成法律文件」。
        // 重复一遍只是浪费首屏空间。

        // 正文
        android.widget.TextView tv = new android.widget.TextView(this);
        tv.setText(licenseText());
        tv.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 13f);
        tv.setLineSpacing(0, 1.45f);
        tv.setIncludeFontPadding(false);
        content.addView(tv, new android.widget.LinearLayout.LayoutParams(
                android.view.ViewGroup.LayoutParams.MATCH_PARENT,
                android.view.ViewGroup.LayoutParams.WRAP_CONTENT));

        org.telegram.ox.ui.component.OxDialog.sheetContent(this,
                "\u6cd5\u5f8b\u8bb8\u53ef", content, "\u5173\u95ed", null);
    }

    /**
     * 许可页正文。
     *
     * <p>按「本项目许可 → 各组件」排列，每段前一行说明，后面接完整原文。
     * 许可全文内置在 assets 里，离线可读。
     */
    private String licenseText() {
        StringBuilder sb = new StringBuilder();
        sb.append("OrionekoX 采用 GNU Affero General Public License v3.0（或任何更新版本）授权。\n");
        sb.append("你可以自由使用、修改、再分发，但再分发时必须同样开源，");
        sb.append("并保留版权与许可声明。\n");
        sb.append("AGPL 第 13 条另有要求：如果你把这套软件作为网络服务提供给别人用，");
        sb.append("必须向使用者提供对应的完整源码。\n");
        sb.append("完整源码：github.com/BlanCatOra/OrionekoX\n");

        appendLicense(sb, "GNU Affero General Public License v3.0 或更新版本（AGPL-3.0-or-later）全文", "AGPL-3.0.txt");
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
                //
                // 原来第二段是「AI 生成的代码可能存在漏洞或不合理的实现。
                // 使用前请自行评估风险。」——没人问、也没人在意，读起来像
                // 在替自己开脱。第一段已经把分工说清楚了，够了。
                body = "\u672c\u8f6f\u4ef6\u7684\u754c\u9762\u4ee3\u7801\u3001\u4ea4\u4e92\u903b\u8f91"
                        + "\u548c\u6587\u6863\u7531 AI \u7f16\u5199\u3002"
                        + "\u4eba\u5de5\u8d1f\u8d23\u9700\u6c42\u3001\u5ba1\u67e5\u548c\u9a8c\u6536\u3002";
                break;
            case 1:
            default:
                body = licenseText();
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

    /**
     * M5.15：设置内搜索。
     *
     * <p>搜索条此前没有点击处理，而「清除搜索历史」清的是一个从未写入的键——
     * 两边都是空转。这里补上真实搜索：按关键词过滤设置行，并记录搜索过的词，
     * 让「清除搜索历史」清的是真实数据。
     */
    private int dp(float v) {
        return Math.round(android.util.TypedValue.applyDimension(
                android.util.TypedValue.COMPLEX_UNIT_DIP, v,
                getResources().getDisplayMetrics()));
    }

    private void showSettingsSearch() {
        if (isFinishing() || isDestroyed()) return;
        OxSettingsView view = this.currentView;
        if (view == null) return;

        android.widget.LinearLayout box = new android.widget.LinearLayout(this);
        box.setOrientation(android.widget.LinearLayout.VERTICAL);
        final android.widget.EditText input = new android.widget.EditText(this);
        input.setSingleLine(true);
        input.setHint("搜索设置项");
        input.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 15);
        int pad = Math.round(16 * getResources().getDisplayMetrics().density);
        input.setPadding(pad, Math.round(10 * getResources().getDisplayMetrics().density), pad, Math.round(10 * getResources().getDisplayMetrics().density));
        box.addView(input, new android.widget.LinearLayout.LayoutParams(-1, Math.round(48 * getResources().getDisplayMetrics().density)));

        final android.widget.LinearLayout results = new android.widget.LinearLayout(this);
        results.setOrientation(android.widget.LinearLayout.VERTICAL);
        android.widget.ScrollView scroll = new android.widget.ScrollView(this);
        scroll.addView(results, new android.widget.LinearLayout.LayoutParams(-1, -2));
        box.addView(scroll, new android.widget.LinearLayout.LayoutParams(-1, Math.round(320 * getResources().getDisplayMetrics().density)));

        final android.app.Dialog dialog = org.telegram.ox.ui.component.OxDialog.contentDialog(
                this, "搜索设置", box);
        final Runnable[] refresh = new Runnable[1];
        refresh[0] = () -> {
            results.removeAllViews();
            String q = input.getText() == null ? "" : input.getText().toString().trim();
            java.util.List<String[]> hits = OxSettingsView.searchRows(q);
            if (q.isEmpty()) {
                // 空关键词时给最近搜索过的词，点一下直接回填。
                java.util.List<String> history = org.telegram.ox.OxMode.searchHistory();
                android.widget.TextView hint = new android.widget.TextView(this);
                hint.setText(history.isEmpty() ? "输入关键词，例如「隐私」「通知」「皮肤」"
                        : "最近搜索");
                hint.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12);
                hint.setTextColor(org.telegram.ox.ui.shell.OxMaterial.muted(
                        org.telegram.ox.ui.skin.SkinEngine.isDark()));
                hint.setPadding(dp(4), dp(8), dp(4), dp(8));
                results.addView(hint, new android.widget.LinearLayout.LayoutParams(-1, -2));
                for (String h : history) {
                    android.widget.TextView chip = new android.widget.TextView(this);
                    chip.setText(h);
                    chip.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 15);
                    chip.setPadding(dp(4), dp(12), dp(4), dp(12));
                    chip.setClickable(true);
                    chip.setOnClickListener(v -> input.setText(h));
                    results.addView(chip, new android.widget.LinearLayout.LayoutParams(-1, -2));
                }
                return;
            }
            if (hits.isEmpty()) {
                android.widget.TextView none = new android.widget.TextView(this);
                none.setText("没有匹配的设置项");
                none.setPadding(dp(4), dp(12), dp(4), dp(12));
                results.addView(none, new android.widget.LinearLayout.LayoutParams(-1, -2));
                return;
            }
            for (String[] row : hits) {
                android.widget.TextView item = new android.widget.TextView(this);
                item.setText(row[3] + " · " + row[2]);
                item.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 15);
                item.setPadding(dp(4), dp(12), dp(4), dp(12));
                item.setClickable(true);
                item.setOnClickListener(v -> {
                    String query = input.getText() == null ? "" : input.getText().toString().trim();
                    if (!query.isEmpty()) org.telegram.ox.OxMode.addSearchHistory(query);
                    try {
                        dialog.dismiss();
                    } catch (Throwable ignored) { }
                    onRowClick(view, row[1], row[2]);
                });
                results.addView(item, new android.widget.LinearLayout.LayoutParams(-1, -2));
            }
        };
        input.addTextChangedListener(new android.text.TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int a, int b, int c) { }
            @Override public void onTextChanged(CharSequence s, int a, int b, int c) { }
            @Override public void afterTextChanged(android.text.Editable e) { refresh[0].run(); }
        });
        refresh[0].run();
        input.requestFocus();
    }

    private void onRowClick(@NonNull OxSettingsView view,
                            @NonNull String rowId, @NonNull String label) {
        switch (rowId) {
            case "nickname":
                // G-03：这一行现在就叫「昵称」，点它直接改昵称。
                // 头像的入口在账户栏的头像上（点头像弹五选项），
                // 不再挤在这一行里。
                editNickname(view);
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
            case "wirelesspair":
                view.showWirelessPair();
                break;
            case "toolpolicy":
                startActivity(new android.content.Intent(this,
                        org.telegram.ox.ui.settings.OxToolsPage.class));
                break;
            case "planlog":
                // I-05：执行记录独立页面。
                startActivity(new android.content.Intent(this,
                        org.telegram.ox.ui.settings.OxSettingsSubActivity.class)
                        .putExtra(org.telegram.ox.ui.settings.OxSettingsSubActivity.EXTRA_PAGE,
                                org.telegram.ox.ui.settings.OxSettingsSubActivity.PAGE_PLANLOG));
                break;
            case "backup":
                startActivity(new android.content.Intent(this,
                        org.telegram.ox.ui.settings.OxBackupPage.class));
                break;
            // ---------- 隐私 ----------
            // 2026-11-11：隐私改成子页（从账户组进），日志级别和诊断报告都在里面。
            case "privacy":
                startActivity(new android.content.Intent(this,
                        org.telegram.ox.ui.settings.OxSettingsSubActivity.class)
                        .putExtra(org.telegram.ox.ui.settings.OxSettingsSubActivity.EXTRA_PAGE,
                                org.telegram.ox.ui.settings.OxSettingsSubActivity.PAGE_PRIVACY));
                break;
            case "log":
                showLogLevelPicker();
                break;
            case "diagnostics":
                showDiagnostics();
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
            case "oss":
                // G-13：开源许可页——AGPL-3.0 全文 + 依赖库列表。
                showOssLicenses();
                break;
            case "update":
                // G-13：检查更新。
                checkForUpdates();
                break;
            default:
                org.telegram.ox.ui.component.OxDialog.toast(this, label + "\uff1a\u8fd9\u4e00\u9879\u8fd8\u5728\u5f00\u53d1\u4e2d");
                break;
        }
    }

    /**
     * 诊断报告：先预览，再由用户决定导出还是取消。
     *
     * <p>NX08 要求「用户预览/导出/取消/清理；不自动上传」。所以这里不直接
     * 写文件，也不发任何请求——只把脱敏后的文本摆出来，导出是用户按的。
     */
    /**
     * G-12：日志级别选择。
     *
     * <p>原来「日志」这一项没有 case，点了落到 default 弹「还在开发中」。
     * 现在给四档：关闭 / 仅错误 / 标准 / 详细，存 SharedPreferences。
     */
    private void showLogLevelPicker() {
        String[] labels = {"\u5173\u95ed", "\u4ec5\u9519\u8bef",
                "\u6807\u51c6", "\u8be6\u7ec6"};
        String[] keys = {"off", "error", "info", "verbose"};
        String current = getSharedPreferences("ox_log", MODE_PRIVATE)
                .getString("level", "error");
        int picked = 1;
        for (int i = 0; i < keys.length; i++) if (keys[i].equals(current)) picked = i;
        org.telegram.ox.ui.component.OxDialog.Item[] items =
                new org.telegram.ox.ui.component.OxDialog.Item[labels.length];
        for (int i = 0; i < labels.length; i++) {
            items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                    labels[i], false, i == picked);
        }
        org.telegram.ox.ui.component.OxDialog.sheet(this, "\u65e5\u5fd7\u7ea7\u522b",
                items, which -> {
                    getSharedPreferences("ox_log", MODE_PRIVATE).edit()
                            .putString("level", keys[which]).apply();
                    org.telegram.ox.ui.component.OxDialog.toast(this,
                            "\u65e5\u5fd7\u7ea7\u522b\uff1a" + labels[which]);
                });
    }

    private void showDiagnostics() {
        // X-06：readLogTail 起 logcat 子进程 + 读 400 行，在主线程会卡界面
        // （实测几百毫秒）。挪到 IO 线程，读完再回主线程弹对话框。
        org.telegram.ox.OxRuntime.io().execute(() -> {
            String report = org.telegram.ox.OxDiagnostics.build(readLogTail());
            org.telegram.ox.OxRuntime.runOnUi(() -> {
                if (isFinishing() || isDestroyed()) return;
                org.telegram.ox.ui.component.OxDialog.form(this,
                        "\u8bca\u65ad\u62a5\u544a",
                        buildDiagnosticsBody(report),
                        "\u5bfc\u51fa",
                        () -> askDiagnosticsName(report));
            });
        });
    }

    /** 预览正文：说明 + 前若干行，够看清内容又不至于把对话框撑爆。 */
    @NonNull
    private android.view.View buildDiagnosticsBody(@NonNull String report) {
        android.widget.LinearLayout box = new android.widget.LinearLayout(this);
        box.setOrientation(android.widget.LinearLayout.VERTICAL);
        int pad = Math.round(4 * getResources().getDisplayMetrics().density);
        box.setPadding(pad, pad, pad, pad);

        android.widget.TextView note = new android.widget.TextView(this);
        note.setText("\u4e0b\u9762\u662f\u5373\u5c06\u5bfc\u51fa\u7684\u5168\u90e8\u5185\u5bb9\uff0c"
                + "\u5df2\u8131\u654f\u3002\u4e0d\u4f1a\u81ea\u52a8\u4e0a\u4f20\uff0c"
                + "\u4e5f\u4e0d\u4f1a\u53d1\u9001\u5230\u4efb\u4f55\u670d\u52a1\u5668\u3002");
        note.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 13f);
        note.setAlpha(0.72f);
        box.addView(note);

        android.widget.TextView body = new android.widget.TextView(this);
        body.setText(report);
        body.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 11f);
        body.setTypeface(android.graphics.Typeface.MONOSPACE);
        body.setTextIsSelectable(true);
        android.widget.ScrollView scroll = new android.widget.ScrollView(this);
        scroll.addView(body);
        android.widget.LinearLayout.LayoutParams lp = new android.widget.LinearLayout.LayoutParams(
                android.view.ViewGroup.LayoutParams.MATCH_PARENT, Math.round(320 * getResources().getDisplayMetrics().density));
        lp.topMargin = pad;
        box.addView(scroll, lp);
        return box;
    }

    /**
     * G-12：导出前让用户命名。
     *
     * <p>原来直接写死 {@code diagnostics-yyyyMMdd-HHmmss.md}，用户没法区分
     * 多次导出的文件。现在先弹输入框，默认值仍是时间戳，用户可以改。
     */
    private void askDiagnosticsName(@NonNull String report) {
        String def = "diagnostics-" + new java.text.SimpleDateFormat(
                "yyyyMMdd-HHmmss", java.util.Locale.US).format(new java.util.Date());
        android.widget.EditText input = new android.widget.EditText(this);
        input.setText(def);
        input.setSingleLine(true);
        input.setSelection(def.length());
        org.telegram.ox.ui.component.OxDialog.editText(this,
                "\u5bfc\u51fa\u8bca\u65ad\u62a5\u544a", input, "\u5bfc\u51fa",
                name -> exportDiagnostics(report, name));
    }

    /** 导出：写进应用私有目录，给出真实路径；失败如实报错。 */
    private void exportDiagnostics(@NonNull String report, @NonNull String rawName) {
        try {
            java.io.File dir = new java.io.File(getFilesDir(), "oxdiagnostics");
            if (!dir.exists() && !dir.mkdirs()) throw new java.io.IOException("\u65e0\u6cd5\u521b\u5efa\u76ee\u5f55");
            // 文件名清洗：去掉路径分隔符和 ..，防止写到目录外。
            String safe = rawName.replace('/', '_').replace('\\', '_')
                    .replace("..", "_").trim();
            if (safe.isEmpty()) safe = "diagnostics";
            String name = safe.endsWith(".md") ? safe : safe + ".md";
            java.io.File out = new java.io.File(dir, name);
            try (java.io.FileOutputStream stream = new java.io.FileOutputStream(out)) {
                stream.write(report.getBytes(java.nio.charset.StandardCharsets.UTF_8));
            }
            org.telegram.ox.ui.component.OxDialog.alert(this,
                    "\u5df2\u5bfc\u51fa",
                    "\u5199\u5165 " + out.getAbsolutePath() + "\uff08" + out.length() + " \u5b57\u8282\uff09\u3002");
        } catch (Exception failure) {
            org.telegram.ox.ui.component.OxDialog.alert(this,
                    "\u5bfc\u51fa\u5931\u8d25", String.valueOf(failure.getMessage()));
        }
    }

    /** 取日志尾巴；取不到就返回空串，报告里会写明没有日志。 */
    @NonNull
    private String readLogTail() {
        try {
            Process process = new ProcessBuilder("logcat", "-d", "-t", "400")
                    .redirectErrorStream(true).start();
            java.io.BufferedReader reader = new java.io.BufferedReader(
                    new java.io.InputStreamReader(process.getInputStream(), java.nio.charset.StandardCharsets.UTF_8));
            StringBuilder sb = new StringBuilder();
            String line;
            while ((line = reader.readLine()) != null) sb.append(line).append('\n');
            process.waitFor();
            return sb.toString();
        } catch (Exception unavailable) {
            return "";
        }
    }

    /**
     * 「昵称与头像」的入口：先问改哪个。
     *
     * <p>两项都能改，所以不能直接弹昵称框——用户点进来想换头像会找不到。
     */
    private void pickProfileAction(@NonNull OxSettingsView view) {
        // M3.3：这个弹层只负责头像本身。
        // 「改昵称」有自己的行入口；Emoji 与图片地址是上一版遗留的替代入口，
        // 既不符合「头像 = 一张真实图片」的模型，也和裁剪链路不一致，已移除。
        String[] labels = {"从相册选择", "恢复默认"};
        org.telegram.ox.ui.component.OxDialog.list(this, labels, which -> {
            if (which == 0) pickAvatar();
            else resetAvatar(view);
        });
    }

    /** M3.3：恢复默认——清掉路径同时删除落盘文件，避免下次又冒出一张旧头像。 */
    private void resetAvatar(@NonNull OxSettingsView view) {
        org.telegram.ox.OxMode.setAvatarPath("");
        java.io.File dir = new java.io.File(getFilesDir(), "oxavatar");
        java.io.File[] files = dir.listFiles();
        if (files != null) {
            for (java.io.File f : files) f.delete();
        }
        view.refreshValues();
        org.telegram.ox.ui.component.OxDialog.toast(this, "已恢复默认头像");
    }

    /** 头像文件路径。目录建不出来时返回 null 并提示。 */
    @Nullable
    private java.io.File avatarFile() {
        java.io.File dir = new java.io.File(getFilesDir(), "oxavatar");
        if (!dir.exists() && !dir.mkdirs()) {
            org.telegram.ox.ui.component.OxDialog.toast(this, "建不了头像目录");
            return null;
        }
        return new java.io.File(dir, "avatar.png");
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
        if (req == REQ_AVATAR) {
            if (result != RESULT_OK || data == null || data.getData() == null) return;
            // M3.4：选完图先进裁剪页，不直接把原图当头像。
            startActivityForResult(new android.content.Intent(this,
                            org.telegram.ox.ui.settings.OxAvatarCropActivity.class)
                            .putExtra(org.telegram.ox.ui.settings.OxAvatarCropActivity.EXTRA_URI,
                                    data.getData().toString()),
                    REQ_CROP);
            return;
        }
        if (req == REQ_CROP && result == RESULT_OK) {
            // 裁剪页已把文件写进私有目录并设置路径；这里不 recreate 整页，
            // 只刷新值（头像 View 每次从文件解码，没有全局图片缓存要清）。
            currentView.refreshValues();
            org.telegram.ox.ui.component.OxDialog.toast(this, "头像已更新");
        }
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
