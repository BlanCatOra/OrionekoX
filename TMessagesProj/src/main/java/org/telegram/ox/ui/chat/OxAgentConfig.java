package org.telegram.ox.ui.chat;

import org.telegram.ox.ui.component.OxInput;
import android.app.Activity;
import android.content.Context;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxAccessPlan;
import org.telegram.ox.OxAgent;
import org.telegram.ox.OxAgentStore;
import org.telegram.ox.OxHarnessAdapter;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * Agent 配置页。三种接入都在这里配。
 *
 * <p>形态一（API 直连）：填 Base URL + API Key + 模型名。
 * <p>形态二（OxLinux + harness）：选 harness 类型，填桥接地址和 token。
 * <p>形态三（其他设备）：选 device，填设备地址（传输层还没实现，会明确报错）。
 */
public final class OxAgentConfig {

    private static final float PAD = 20f;
    private static final float GAP = 14f;
    private static final float FIELD_H = 46f;
    private static final float LABEL_SP = 12f;
    private static final float FIELD_SP = 14f;

    private OxAgentConfig() {
    }

    /** 打开配置页。保存后回调。 */
    public static void show(@NonNull Activity activity, @NonNull OxAgent agent,
                            @Nullable Runnable onSaved) {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int bg = page.color("background", 0xFFF6F2E9);
        int fg = page.color("foreground", 0xFF0A251F);
        int muted = page.color("muted", 0xFF666D60);
        int surface = page.color("surface", 0xFFFFFCF3);
        int accent = page.color("accent", 0xFFC8EF6A);
        int onAccent = page.color("accentOn", 0xFF141210);

        ScrollView scroll = new ScrollView(activity);
        scroll.setBackgroundColor(org.telegram.ox.ui.shell.OxMaterial.enabled()?0:bg);
        LinearLayout col = new LinearLayout(activity);
        col.setOrientation(LinearLayout.VERTICAL);
        col.setPadding(dp(activity, PAD), dp(activity, PAD), dp(activity, PAD), dp(activity, PAD));

        // 顶部：返回 + 标题
        LinearLayout header = new LinearLayout(activity);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);

        TextView back = new TextView(activity);
        back.setText("\u2039");
        back.setTextSize(TypedValue.COMPLEX_UNIT_SP, 26);
        back.setTextColor(fg);
        back.setIncludeFontPadding(false);
        back.setGravity(Gravity.CENTER);
        back.setClickable(true);
        back.setContentDescription("返回");
        back.setFocusable(true);
        header.addView(back, new LinearLayout.LayoutParams(
                dp(activity, 40), dp(activity, 40)));

        TextView title = new TextView(activity);
        title.setText("Agent \u63a5\u5165");
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, 17);
        title.setTypeface(OxFonts.medium(activity));
        title.setTextColor(fg);
        title.setIncludeFontPadding(false);
        header.addView(title, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        col.addView(header, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, 48)));

        // Dialog 先建出来，后面的返回和保存都要用它
        final android.app.Dialog d = new android.app.Dialog(activity);
        org.telegram.ox.ui.shell.OxPresentation.own(d,activity);
        d.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE);
        back.setOnClickListener(v -> d.dismiss());

        // ── 接入方式（M3.8）──
        //
        // 三种主线（API Key / OxLinux 容器 / 局域网服务）直接列出来；已打通传输层的
        // 桥接 harness 放在二级面板。没有执行路径的 device 不再出现在任何列表里，
        // 也不再有任何方式能选到它（由 OxAccessPlan 统一过滤）。
        //
        // 关键修复：原来不管选哪种接入方式，页面都摆着「Base URL（API 直连用）」和
        // 「API Key」，保存时还无条件读这两个框——容器/局域网路径被当成 API 路径。
        // 现在按方式显隐各自的字段容器，容器路径不出现任何 API 字段。
        col.addView(label(activity, "接入方式", muted));
        final String[] harness = { OxAccessPlan.normalize(agent.harness) };
        final LinearLayout apiBox = new LinearLayout(activity);
        apiBox.setOrientation(LinearLayout.VERTICAL);
        final LinearLayout containerBox = new LinearLayout(activity);
        containerBox.setOrientation(LinearLayout.VERTICAL);
        final LinearLayout lanBox = new LinearLayout(activity);
        lanBox.setOrientation(LinearLayout.VERTICAL);
        final LinearLayout bridgeBox = new LinearLayout(activity);
        bridgeBox.setOrientation(LinearLayout.VERTICAL);
        // 模型名与「从后端拉模型」对 API 直连和局域网都有意义（都是 OpenAI 兼容端点），
        // 桥接方式由 CLI 自己管模型，容器方式由容器里 harness 管，因此不给这块。
        final LinearLayout modelBox = new LinearLayout(activity);
        modelBox.setOrientation(LinearLayout.VERTICAL);

        TextView harnessBtn = button(activity, OxAccessPlan.labelOf(harness[0]), surface, fg);
        org.telegram.ox.ui.shell.OxAction.apply(harnessBtn,org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        final TextView accessHint = new TextView(activity);
        accessHint.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
        accessHint.setTextColor(muted);
        accessHint.setIncludeFontPadding(false);
        accessHint.setPadding(dp(activity, 4), dp(activity, 6), dp(activity, 4), 0);

        final Runnable syncAccess = () -> {
            String mode = OxAccessPlan.normalize(harness[0]);
            harnessBtn.setText(OxAccessPlan.labelOf(mode));
            apiBox.setVisibility(OxAccessPlan.showsApiFields(mode) ? View.VISIBLE : View.GONE);
            containerBox.setVisibility(OxAccessPlan.showsContainerFields(mode)
                    ? View.VISIBLE : View.GONE);
            lanBox.setVisibility(OxAccessPlan.showsLanFields(mode) ? View.VISIBLE : View.GONE);
            bridgeBox.setVisibility(OxAccessPlan.showsBridgeFields(mode) ? View.VISIBLE : View.GONE);
            modelBox.setVisibility(OxAccessPlan.showsApiFields(mode)
                    || OxAccessPlan.showsLanFields(mode) ? View.VISIBLE : View.GONE);
            OxAccessPlan.Entry entry = OxAccessPlan.entryOf(mode);
            String note = entry == null ? "" : entry.note;
            String unavailable = OxAccessPlan.unavailableReason(mode);
            if (!unavailable.isEmpty()) note = unavailable;
            String need = OxAccessPlan.hint(mode);
            accessHint.setText(note + (need.isEmpty() ? "" : "\n" + need));
        };
        harnessBtn.setOnClickListener(v -> {
            java.util.List<OxAccessPlan.Entry> core = OxAccessPlan.coreEntries();
            boolean bridgeNow = OxAccessPlan.isBridge(harness[0]);
            org.telegram.ox.ui.component.OxDialog.Item[] items =
                    new org.telegram.ox.ui.component.OxDialog.Item[core.size() + 1];
            for (int i = 0; i < core.size(); i++) {
                OxAccessPlan.Entry e = core.get(i);
                items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                        e.label, false, e.id.equals(OxAccessPlan.normalize(harness[0])));
            }
            items[core.size()] = new org.telegram.ox.ui.component.OxDialog.Item(
                    bridgeNow
                            ? "桥接 Harness · " + OxAccessPlan.labelOf(harness[0])
                            : "桥接 Harness…",
                    false, bridgeNow);
            OxDialog.sheet(activity, "接入方式", items, which -> {
                if (which < core.size()) {
                    harness[0] = core.get(which).id;
                    syncAccess.run();
                    return;
                }
                showBridgePicker(activity, harness, syncAccess);
            });
        });
        col.addView(harnessBtn, fieldLp(activity));
        col.addView(accessHint, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(apiBox, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(containerBox, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(lanBox, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(modelBox, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(bridgeBox, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // OxLinux 容器：只展示真实磁盘状态，不收任何 API 字段。
        boolean containerReady = org.telegram.ox.OxContainerManager.isRootfsReady();
        TextView containerStatus = new TextView(activity);
        containerStatus.setText(containerReady
                ? "容器已就绪：会话由容器内的 OxLinux 接管，不需要 API Key。"
                : "容器尚未安装：到 设置 › 终端 › 安装 OxLinux 容器 里安装后再用；这一步不需要 API Key。");
        containerStatus.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        containerStatus.setTextColor(containerReady ? accent : muted);
        containerStatus.setIncludeFontPadding(false);
        containerStatus.setPadding(dp(activity, 14), dp(activity, 10), dp(activity, 14), dp(activity, 10));
        containerBox.addView(containerStatus, fieldLp(activity));

        // 敏感字段的统一实现（M3.10）：掩码 + 显隐 + 禁自动填充，三处入口同一套行为。
        final java.util.function.Function<EditText, LinearLayout> secretRow = field -> {
            TextView reveal = button(activity, "显示", surface, fg);
            org.telegram.ox.ui.shell.OxAction.apply(reveal,
                    org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
            return org.telegram.ox.ui.component.OxSecretInput.rowWithReveal(
                    activity, field, reveal, dp(activity, 8));
        };

        // 首次打开就按当前接入方式定好显隐；否则四个区块会一起显示。
        syncAccess.run();

        // ── API 直连字段 ──
        // B-06：Base URL 的控件先建出来（Provider 预设要往里填值），
        // 但 addView 放到 Provider 预设之后，保证页面顺序是
        // 接入方式 → Provider 预设 → Base URL → API Key → 模型。
        EditText baseUrl = field(activity, agent.baseUrl, "https://api.deepseek.com", surface, fg, muted);

        // ── Provider 预设 ──
        // 选预设会把 Base URL 填进去，用户仍可改。这是「全局 Provider 管理」
        // 在 Agent 侧的入口：预设只是起点，不是限制。
        final String[] providerId = {agent.providerId == null ? "custom" : agent.providerId};
        apiBox.addView(label(activity, "Provider 预设", muted));
        TextView providerBtn = button(activity, providerLabel(providerId[0]), surface, fg);
        org.telegram.ox.ui.shell.OxAction.apply(providerBtn,
                org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        Runnable syncProviderBtnIcon = () -> {
            org.telegram.ox.OxProviderPreset curP =
                    org.telegram.ox.OxProviderPreset.byId(providerId[0]);
            android.graphics.drawable.Drawable ic =
                    org.telegram.ox.ui.icon.OxProviderIcons.loadPresetIcon(
                            activity, curP, SkinEngine.isDark(), 18f);
            providerBtn.setCompoundDrawables(ic, null, null, null);
            providerBtn.setCompoundDrawablePadding(dp(activity, 8));
        };
        syncProviderBtnIcon.run();
        providerBtn.setOnClickListener(v -> {
            java.util.List<org.telegram.ox.OxProviderPreset> presets =
                    org.telegram.ox.OxProviderPreset.ALL;
            boolean darkSheet = SkinEngine.isDark();
            org.telegram.ox.ui.component.OxDialog.Item[] items =
                    new org.telegram.ox.ui.component.OxDialog.Item[presets.size()];
            for (int i = 0; i < presets.size(); i++) {
                org.telegram.ox.OxProviderPreset preset = presets.get(i);
                android.graphics.drawable.Drawable ic =
                        org.telegram.ox.ui.icon.OxProviderIcons.loadPresetIcon(
                                activity, preset, darkSheet, 22f);
                items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                        preset.name, false, preset.id.equals(providerId[0]), ic);
            }
            OxDialog.sheet(activity, "Provider 预设", items, which -> {
                org.telegram.ox.OxProviderPreset preset = presets.get(which);
                String previousId = providerId[0];
                providerId[0] = preset.id;
                providerBtn.setText(preset.name);
                syncProviderBtnIcon.run();
                String filled = org.telegram.ox.OxProviderPreset.baseUrlAfterSwitch(
                        baseUrl.getText().toString(), previousId, preset);
                if (!filled.isEmpty()) baseUrl.setText(filled);
            });
        });
        apiBox.addView(providerBtn, fieldLp(activity));

        // ── API Key 直连字段（B-06：放在 Provider 预设之后）──
        apiBox.addView(label(activity, "Base URL", muted));
        apiBox.addView(baseUrl, fieldLp(activity));


        // ── 局域网接入字段（R02）──
        // 只在选了「局域网服务」时显示：别的接入方式用不到内网地址，
        // 一直摆着会让用户以为必须填。
        lanBox.addView(label(activity, "内网地址", muted));
        EditText lanUrl = field(activity,
                agent.harnessEndpoint == null ? "" : agent.harnessEndpoint,
                "http://<内网IP>:11434/v1", surface, fg, muted);
        lanBox.addView(lanUrl, fieldLp(activity));

        // B-08 / A-08：访问凭证和 key 池控件先建出来
        //（鉴权选择器的 lambda 要控制它们的可见性）。
        EditText lanToken = field(activity,
                agent.harnessToken == null ? "" : agent.harnessToken,
                "多数本地服务不需要", surface, fg, muted);
        EditText lanKeyPool = field(activity,
                agent.harnessKeyPool == null ? "" : agent.harnessKeyPool,
                "key1, key2, key3", surface, fg, muted);

        // B-08：鉴权方式选择器。四种：Bearer / 自定义头 / 自定义请求头 / 不鉴权。
        lanBox.addView(label(activity, "鉴权方式", muted));
        final String[] authType = {agent.harnessAuthType == null
                ? "bearer" : agent.harnessAuthType.trim().toLowerCase(java.util.Locale.ROOT)};
        // M3.10：访问凭证与 API Key 共用同一套敏感字段行为（掩码 + 显隐 + 禁自动填充）。
        org.telegram.ox.ui.component.OxSecretInput.harden(lanToken, true);
        final LinearLayout lanTokenRow = secretRow.apply(lanToken);
        lanTokenRow.setVisibility("none".equals(authType[0]) ? View.GONE : View.VISIBLE);
        final String[] authLabels = {"Bearer Token", "\u81ea\u5b9a\u4e49\u8bf7\u6c42\u5934\u540d",
                "\u81ea\u5b9a\u4e49\u8bf7\u6c42\u5934", "\u4e0d\u9274\u6743"};
        final String[] authKeys = {"bearer", "header", "custom", "none"};
        TextView authBtn = button(activity, authLabelOf(authType[0]), surface, fg);
        org.telegram.ox.ui.shell.OxAction.apply(authBtn,
                org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        lanBox.addView(authBtn, fieldLp(activity));

        // 头名输入（仅 header 模式显示）
        EditText lanHeaderName = field(activity,
                agent.harnessHeaderName == null ? "" : agent.harnessHeaderName,
                "X-API-Key", surface, fg, muted);
        lanHeaderName.setVisibility("header".equals(authType[0])
                ? View.VISIBLE : View.GONE);
        lanBox.addView(lanHeaderName, fieldLp(activity));

        // 自定义头输入（仅 custom 模式显示）
        EditText lanCustom = field(activity,
                agent.harnessCustomHeaders == null ? "" : agent.harnessCustomHeaders,
                "{\"X-Api-Key\":\"xxx\"}", surface, fg, muted);
        lanCustom.setVisibility("custom".equals(authType[0])
                ? View.VISIBLE : View.GONE);
        lanBox.addView(lanCustom, fieldLp(activity));

        authBtn.setOnClickListener(v -> {
            int cur = 0;
            for (int i = 0; i < authKeys.length; i++) {
                if (authKeys[i].equals(authType[0])) { cur = i; break; }
            }
            OxDialog.list(activity, authLabels, which -> {
                authType[0] = authKeys[which];
                authBtn.setText(authLabels[which]);
                lanHeaderName.setVisibility("header".equals(authType[0])
                        ? View.VISIBLE : View.GONE);
                lanCustom.setVisibility("custom".equals(authType[0])
                        ? View.VISIBLE : View.GONE);
                lanTokenRow.setVisibility("none".equals(authType[0])
                        ? View.GONE : View.VISIBLE);
                lanKeyPool.setVisibility("none".equals(authType[0])
                        ? View.GONE : View.VISIBLE);
            });
        });

        // A-08：多 key 池。照 Operit 的「API key pool」和 Kelivo 的「Multi-Key Mode」。
        // 非空时按轮询用池里的 key，上面的访问凭证被忽略。
        lanBox.addView(label(activity, "API Key 池（可选，逗号或换行分隔）", muted));
        lanKeyPool.setVisibility("none".equals(authType[0]) ? View.GONE : View.VISIBLE);
        lanBox.addView(lanKeyPool, fieldLp(activity));

        lanBox.addView(label(activity, "访问凭证（可留空）", muted));
        lanBox.addView(lanTokenRow, fieldLp(activity));

        // 测试：真的发一次请求，成功显示模型数，失败显示具体原因。
        TextView lanTest = button(activity, "测试局域网连接", surface, fg);
        org.telegram.ox.ui.shell.OxAction.apply(lanTest,
                org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        lanTest.setOnClickListener(v -> {
            String url = lanUrl.getText().toString().trim();
            if (url.isEmpty()) {
                OxDialog.toast(activity, "先填内网地址");
                return;
            }
            if (!url.startsWith("http://") && !url.startsWith("https://")) {
                OxDialog.toast(activity, "地址要以 http:// 或 https:// 开头");
                return;
            }
            lanTest.setEnabled(false);
            lanTest.setText("测试中…");
            String token = lanToken.getText().toString().trim();
            org.telegram.ox.OxModelHub.fetchModels(url, token, (list, error) -> {
                activity.runOnUiThread(() -> {
                    lanTest.setEnabled(true);
                    if (error != null) {
                        lanTest.setText("测试失败：" + error);
                        return;
                    }
                    lanTest.setText("连接成功 · " + list.size() + " 个模型");
                });
            });
        });
        lanBox.addView(lanTest, fieldLp(activity));

        // lanBox 已在上面的接入方式区块加入页面；这里只填内容，不再重复 addView。

        apiBox.addView(label(activity, "API Key", muted));
        EditText apiKey = field(activity, agent.apiKey, "sk-...", surface, fg, muted);
        // B-02 / M3.10：掩码 + 显隐切换走统一实现，不再各页重写一遍。
        org.telegram.ox.ui.component.OxSecretInput.harden(apiKey, true);
        apiBox.addView(secretRow.apply(apiKey), fieldLp(activity));

        modelBox.addView(label(activity, "模型名", muted));
        EditText model = field(activity, agent.model, "deepseek-flash", surface, fg, muted);
        modelBox.addView(model, fieldLp(activity));
        // 从后端拉模型列表：失败保留明确错误，不静默。
        TextView fetch = button(activity, "从后端获取模型列表", surface, fg);
        org.telegram.ox.ui.shell.OxAction.apply(fetch,
                org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        fetch.setOnClickListener(v -> {
            boolean lanMode = OxAccessPlan.showsLanFields(harness[0]);
            String url = lanMode
                    ? lanUrl.getText().toString().trim()
                    : baseUrl.getText().toString().trim();
            String key = lanMode
                    ? lanToken.getText().toString().trim()
                    : apiKey.getText().toString().trim();
            if (url.isEmpty()) {
                org.telegram.ox.ui.component.OxDialog.toast(activity,
                        lanMode ? "先填内网地址" : "先填 Base URL");
                return;
            }
            fetch.setEnabled(false);
            fetch.setText("获取中…");
            org.telegram.ox.OxAgent probe = OxAgentStore.loadAgent(agent.id);
            if (probe == null) probe = agent;
            probe.baseUrl = url;
            probe.apiKey = key;
            // B-03：三态 + 多选 + 能力徽章。
            //
            // 原来只有「成功」一条路：失败弹 toast、空列表弹 toast，用户
            // 不知道是网络问题还是后端没模型；而且是单选、点一下就生效，
            // 误触无法撤销（B-03 明确说 RikkaHub 的「立即生效无确认」是缺陷）。
            org.telegram.ox.OxModelHub.fetchModelInfo(probe, (infos, error) -> {
                fetch.setEnabled(true);
                fetch.setText("从后端获取模型列表");
                if (error != null && !error.isEmpty()) {
                    // error 态：说清原因 + 给重试按钮。
                    org.telegram.ox.ui.component.OxDialog.confirm(activity,
                            "获取模型失败", error, "重试",
                            () -> fetch.performClick(), false);
                    return;
                }
                if (infos == null || infos.isEmpty()) {
                    org.telegram.ox.ui.component.OxDialog.confirm(activity,
                            "后端没有返回模型",
                            "这个地址的 /models 返回了空列表。检查 Base URL 是否带 /v1，"
                                    + "或者后端是否需要额外权限。", "重试",
                            () -> fetch.performClick(), false);
                    return;
                }
                String[] labels = new String[infos.size()];
                String[] badges = new String[infos.size()];
                boolean[] selected = new boolean[infos.size()];
                String current = model.getText().toString().trim();
                for (int i = 0; i < infos.size(); i++) {
                    labels[i] = infos.get(i).id;
                    badges[i] = infos.get(i).badges();
                    selected[i] = infos.get(i).id.equals(current);
                }
                // 标题带上实际来源（F01）：同一个模型名在不同 Provider 下
                // 可能是不同东西，标清来源才知道自己在选什么。
                String host = url;
                try {
                    java.net.URL u = new java.net.URL(url);
                    host = u.getHost() + (u.getPort() > 0 ? ":" + u.getPort() : "");
                } catch (Throwable ignored) {
                    // 解析不出来就用原串，不因为格式化失败挡住选模型。
                }
                OxDialog.multiSheet(activity,
                        "\u9009\u62e9\u6a21\u578b \u00b7 " + host,
                        labels, badges, selected, picked -> {
                            // B-03：多选后只显示选中的。
                            // agent.model 是单值（一个 Agent 同时只跑一个模型），
                            // 所以取第一个勾选的作为当前模型；其余的记进
                            // agent.modelPool，聊天页的模型选择器会用到。
                            if (picked == null || picked.isEmpty()) {
                                org.telegram.ox.ui.component.OxDialog.toast(activity,
                                        "\u6ca1\u9009\u4efb\u4f55\u6a21\u578b\uff0c\u4fdd\u6301\u539f\u503c");
                                return;
                            }
                            java.util.List<String> chosen = new java.util.ArrayList<>();
                            for (int idx : picked) chosen.add(labels[idx]);
                            model.setText(chosen.get(0));
                            agent.modelPool = chosen;
                            if (chosen.size() > 1) {
                                org.telegram.ox.ui.component.OxDialog.toast(activity,
                                        "\u5df2\u9009 " + chosen.size()
                                                + " \u4e2a\uff0c\u5f53\u524d\u7528 " + chosen.get(0));
                            }
                        });
            });
        });
        modelBox.addView(fetch, fieldLp(activity));

        // ── 生成参数 ──
        // 生成参数（F02）。
        //
        // 原来写「留空继承全局」——这是误导。OxModelHub 发请求时直接用
        // agent 上的值（temperature >= 0 就发、topP >= 0 就发），根本没有
        // 全局回退逻辑。留空（0）的真实含义是「不发这个参数，由后端用自己
        // 的默认值」。说成「继承全局」会让用户以为有个全局设置可调，
        // 实际没有。
        //
        // 同时把后端支持情况标出来：top-k 只有部分后端认（OpenAI 兼容接口
        // 多数忽略），标清楚比让用户填了没效果强。
        String harnessId = agent.harness == null ? "" : agent.harness;
        boolean isApi = harnessId.isEmpty() || "api".equals(harnessId);
        col.addView(label(activity, "生成参数（留空 = 用后端默认）", muted));

        final org.telegram.ox.ui.component.OxNumberField temperatureField =
                new org.telegram.ox.ui.component.OxNumberField(activity, 0f, 2f, false,
                        (float) agent.temperature);
        temperatureField.setTag("temperature");
        col.addView(paramRow(activity, "温度", "0–2", temperatureField, agent.temperature > 0),
                fieldLp(activity));

        final org.telegram.ox.ui.component.OxNumberField topPField =
                new org.telegram.ox.ui.component.OxNumberField(activity, 0f, 1f, false, (float) agent.topP);
        topPField.setTag("topP");
        col.addView(paramRow(activity, "top-p", "0–1", topPField, agent.topP > 0),
                fieldLp(activity));

        final org.telegram.ox.ui.component.OxNumberField topKField =
                new org.telegram.ox.ui.component.OxNumberField(activity, 0f, 200f, true, agent.topK);
        topKField.setTag("topK");
        col.addView(paramRow(activity, "top-k", "0 = 不发", topKField, agent.topK > 0),
                fieldLp(activity));

        final org.telegram.ox.ui.component.OxNumberField maxTokensField =
                new org.telegram.ox.ui.component.OxNumberField(activity, 0f, 200000f, true,
                        agent.maxTokens);
        maxTokensField.setTag("maxTokens");
        col.addView(paramRow(activity, "输出上限", "0 = 不发", maxTokensField,
                agent.maxTokens > 0), fieldLp(activity));

        final org.telegram.ox.ui.component.OxNumberField contextField =
                new org.telegram.ox.ui.component.OxNumberField(activity, 0f, 2000000f, true,
                        agent.contextLength);
        contextField.setTag("contextLength");
        col.addView(paramRow(activity, "上下文长度", "0 = 自动", contextField,
                agent.contextLength > 0), fieldLp(activity));

        // 输入 token 上限（F02）。
        //
        // 原来只有「输出上限」和「上下文长度」，没有独立的输入限制。
        // 上下文长度是「带几条历史」，这个是「请求体最多多少 token」，
        // 两件事。超限时从最旧的消息开始丢，不截断当前问题。
        final org.telegram.ox.ui.component.OxNumberField inputLimitField =
                new org.telegram.ox.ui.component.OxNumberField(activity, 0f, 2000000f, true,
                        agent.inputLimit);
        inputLimitField.setTag("inputLimit");
        col.addView(paramRow(activity, "输入上限", "0 = 不限制",
                inputLimitField, agent.inputLimit > 0), fieldLp(activity));

        // ── 桥接 harness 字段（只在选中桥接方式时显示）──
        bridgeBox.addView(label(activity, "Harness 桥接地址（形态二用）", muted));
        EditText endpoint = field(activity, agent.harnessEndpoint, "http://127.0.0.1:8765", surface, fg, muted);
        bridgeBox.addView(endpoint, fieldLp(activity));

        //
        // 自动 = 按 endpoint 的 scheme 判断；显式选了就听用户的。
        TextView transportRow = button(activity,
                "传输层：" + org.telegram.ox.OxTransportPolicy
                        .Transport.fromKey(agent.harnessTransport).label(),
                surface, fg);
        org.telegram.ox.ui.shell.OxAction.apply(transportRow,
                org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        transportRow.setOnClickListener(v -> {
            String[] labels = {
                    "自动（按地址判断）",
                    org.telegram.ox.OxTransportPolicy.Transport.HTTP.label(),
                    org.telegram.ox.OxTransportPolicy.Transport.ACP.label(),
                    org.telegram.ox.OxTransportPolicy.Transport.SSH.label(),
            };
            String[] keys = {"", "http", "acp", "ssh"};
            OxDialog.list(activity, labels, i -> {
                agent.harnessTransport = keys[i];
                transportRow.setText("传输层："
                        + (keys[i].isEmpty() ? "自动" : labels[i]));
                OxDialog.toast(activity, "已设为 " + labels[i]);
            });
        });
        bridgeBox.addView(transportRow, fieldLp(activity));

        //
        // 点一下扫局域网，找到的 bridge 直接填进上面的地址框。
        TextView scanButton = button(activity, "扫描局域网", surface, fg);
        org.telegram.ox.ui.shell.OxAction.apply(scanButton,
                org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        scanButton.setOnClickListener(v -> {
            org.telegram.ox.OxDeviceDiscovery disc =
                    new org.telegram.ox.OxDeviceDiscovery(activity);
            if (!disc.isSupported()) {
                OxDialog.alert(activity, "本机不支持局域网发现",
                        "这个系统没有 NsdManager 服务。请手动填 Harness 桥接地址。");
                return;
            }
            scanButton.setEnabled(false);
            scanButton.setText("扫描中…");
            disc.start(new org.telegram.ox.OxDeviceDiscovery.Listener() {
                @Override public void onChanged(@NonNull java.util.List<
                        org.telegram.ox.OxDeviceDiscovery.Device> devices) {
                    if (devices.isEmpty()) return;
                    String[] labels = new String[devices.size()];
                    for (int i = 0; i < devices.size(); i++) {
                        labels[i] = devices.get(i).toString();
                    }
                    disc.stop();
                    scanButton.setEnabled(true);
                    scanButton.setText("扫描局域网");
                    OxDialog.list(activity, labels, i -> {
                        endpoint.setText(devices.get(i).endpoint());
                        OxDialog.toast(activity, "已填入 " + devices.get(i).endpoint());
                    });
                }

                @Override public void onError(@NonNull String message) {
                    disc.stop();
                    scanButton.setEnabled(true);
                    scanButton.setText("扫描局域网");
                    OxDialog.alert(activity, "扫描失败", message);
                }
            });
            // 8 秒后没结果就收工，别让用户一直等
            new android.os.Handler(android.os.Looper.getMainLooper())
                    .postDelayed(() -> {
                        if (!disc.isRunning()) return;
                        disc.stop();
                        scanButton.setEnabled(true);
                        scanButton.setText("扫描局域网");
                        OxDialog.alert(activity, "没找到设备",
                                "局域网里没有广播 _orionekox-harness._tcp 的机器。\n"
                                        + "确认 bridge 已启动，或手动填地址。");
                    }, 8000);
        });
        bridgeBox.addView(scanButton, fieldLp(activity));

        bridgeBox.addView(label(activity, "Harness Token", muted));
        EditText token = field(activity, agent.harnessToken, "可选", surface, fg, muted);
        org.telegram.ox.ui.component.OxSecretInput.harden(token, true);
        bridgeBox.addView(secretRow.apply(token), fieldLp(activity));

        // 探测桥接能力：NX07 要求「连接/鉴权/恢复/能力协商逐项有真实状态」。
        // 显示的是这次握手**实际谈成**的能力，不是静态枚举里的声明。
        //
        // 放在 Harness 区块而不是局域网区块：能力协商是桥接（形态二）的事，
        // 局域网（形态三）走的是 OpenAI 兼容端点，没有 MCP 握手。
        TextView probeButton = button(activity, "探测桥接能力", surface, fg);
        org.telegram.ox.ui.shell.OxAction.apply(probeButton,
                org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        probeButton.setOnClickListener(v -> {
            String url = endpoint.getText().toString().trim();
            if (url.isEmpty()) {
                OxDialog.toast(activity, "先填 Harness 桥接地址");
                return;
            }
            probeButton.setEnabled(false);
            probeButton.setText("探测中…");
            org.telegram.ox.OxAgent probeAgent = new org.telegram.ox.OxAgent();
            probeAgent.id = agent.id;
            probeAgent.harness = harness[0];
            probeAgent.harnessEndpoint = url;
            probeAgent.harnessToken = token.getText().toString().trim();
            org.telegram.ox.OxHarnessTransport.health(probeAgent, (ok, message, capability) -> {
                activity.runOnUiThread(() -> {
                    probeButton.setEnabled(true);
                    probeButton.setText(ok ? "探测成功" : "探测失败");
                    OxDialog.alert(activity, "桥接能力",
                            message + "\n\n" + describeCapability(capability));
                });
            });
        });
        bridgeBox.addView(probeButton, fieldLp(activity));

        // ── 保存 ──
        TextView save = button(activity, "保存", accent, onAccent);
        org.telegram.ox.ui.shell.OxAction.apply(save,org.telegram.ox.ui.shell.OxAction.Role.PRIMARY);
        LinearLayout.LayoutParams saveLp = fieldLp(activity);
        saveLp.topMargin = dp(activity, 24);
        save.setOnClickListener(v -> {
            // M3.8 / M3.10：校验与写盘都按接入方式分支。
            // 容器路径不读、不要求任何 API 字段；局域网路径只要求地址。
            String mode = OxAccessPlan.normalize(harness[0]);
            String error = "";
            if (OxAccessPlan.showsApiFields(mode)) {
                // 编辑页允许清空配置，但不允许半截配置；引导页仍用严格版校验。
                error = OxAccessPlan.validateApiForEdit(baseUrl.getText().toString(),
                        apiKey.getText().toString());
            } else if (OxAccessPlan.showsLanFields(mode)) {
                error = OxAccessPlan.validateLan(lanUrl.getText().toString());
            } else if (OxAccessPlan.showsBridgeFields(mode)) {
                error = OxAccessPlan.validateBridge(endpoint.getText().toString(),
                        agent.harnessTransport);
            }
            if (!error.isEmpty()) {
                org.telegram.ox.ui.component.OxDialog.toast(activity, error);
                return;
            }
            agent.harness = mode;
            if (OxAccessPlan.showsApiFields(mode)) {
                agent.providerId = providerId[0];
                agent.baseUrl = baseUrl.getText().toString().trim();
                agent.apiKey = apiKey.getText().toString().trim();
                agent.model = model.getText().toString().trim();
            } else if (OxAccessPlan.showsContainerFields(mode)) {
                // 容器路径：只记接入方式与容器开关，不碰已有 Key（用户可能还在别处用）。
                org.telegram.ox.OxMode.setContainerEnabled(true);
            } else if (OxAccessPlan.showsLanFields(mode)) {
                // 局域网用内网地址当 baseUrl——模型请求走的是同一个 OpenAI 兼容端点。
                String lan = lanUrl.getText().toString().trim();
                agent.baseUrl = lan;
                agent.harnessEndpoint = lan;
                agent.harnessToken = lanToken.getText().toString().trim();
                // B-08：鉴权配置一起存。
                agent.harnessAuthType = authType[0];
                agent.harnessHeaderName = lanHeaderName.getText().toString().trim();
                agent.harnessCustomHeaders = lanCustom.getText().toString().trim();
                agent.harnessKeyPool = lanKeyPool.getText().toString().trim();
                agent.model = model.getText().toString().trim();
            } else if (OxAccessPlan.showsBridgeFields(mode)) {
                agent.harnessEndpoint = endpoint.getText().toString().trim();
                agent.harnessToken = token.getText().toString().trim();
            }
            // 参数只在合法时写入；非法值保留原值，不静默变成 0。
            if (temperatureField.valid()) agent.temperature = temperatureField.value();
            if (topPField.valid()) agent.topP = topPField.value();
            if (topKField.valid()) agent.topK = Math.round(topKField.value());
            if (maxTokensField.valid()) agent.maxTokens = Math.round(maxTokensField.value());
            if (contextField.valid()) agent.contextLength = Math.round(contextField.value());
            if (inputLimitField.valid()) agent.inputLimit = Math.round(inputLimitField.value());
            try {
                OxAgentStore.saveAgent(agent);
                OxAgent stored = OxAgentStore.loadAgent(agent.id);
                boolean misread = stored == null
                        || !java.util.Objects.equals(stored.harness, agent.harness);
                if (!misread && (OxAccessPlan.showsApiFields(mode)
                        || OxAccessPlan.showsLanFields(mode))) {
                    misread = !java.util.Objects.equals(stored.baseUrl, agent.baseUrl)
                            || !java.util.Objects.equals(stored.model, agent.model);
                }
                if (misread) throw new IllegalStateException("配置未保存");
            } catch (Throwable t) {
                org.telegram.ox.ui.component.OxDialog.toast(activity,"保存失败，请重试");return;
            }
            if (onSaved != null) onSaved.run();
            d.dismiss();
        });
        col.addView(save, saveLp);

        scroll.addView(col, new ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        if (org.telegram.ox.ui.shell.OxMaterial.enabled())
            org.telegram.ox.ui.shell.OxPopupSurface.apply(scroll,activity.getWindow().getDecorView(),30,SkinEngine.isDark());
        d.setContentView(scroll);
        if (d.getWindow() != null) {
            d.getWindow().setBackgroundDrawable(
                    new android.graphics.drawable.ColorDrawable(bg));
            d.getWindow().setLayout(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT);
        }
        d.show();
        if(d.getWindow()!=null)d.getWindow().setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
        if (org.telegram.ox.ui.shell.OxMaterial.enabled() && d.getWindow()!=null) {
            d.getWindow().setBackgroundDrawableResource(android.R.color.transparent);
            d.getWindow().setLayout(-1,-1);
        }
        // 弹窗进场动画：0.92→1 弹簧缩放 + 淡入
        org.telegram.ox.ui.motion.OxMotion.dialogIn(col);
    }

    /**
     * M3.8：桥接 Harness 的二级选择面板。
     *
     * <p>只列 {@link OxAccessPlan#bridgeEntries()}——也就是
     * {@code OxHarnessTransport.supports()} 为真的那几种。没有传输层的 device
     * 与任何未知 id 都不会出现在这里，避免把用户带进死路。
     */
    private static void showBridgePicker(@NonNull Activity activity,
                                        @NonNull String[] harness,
                                        @NonNull Runnable afterPick) {
        java.util.List<OxAccessPlan.Entry> bridge = OxAccessPlan.bridgeEntries();
        if (bridge.isEmpty()) {
            OxDialog.toast(activity, "当前版本没有可用的桥接方式");
            return;
        }
        org.telegram.ox.ui.component.OxDialog.Item[] items =
                new org.telegram.ox.ui.component.OxDialog.Item[bridge.size()];
        for (int i = 0; i < bridge.size(); i++) {
            OxAccessPlan.Entry e = bridge.get(i);
            items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                    e.label, false, e.id.equals(OxAccessPlan.normalize(harness[0])));
        }
        OxDialog.sheet(activity, "桥接 Harness", items, which -> {
            if (which < 0 || which >= bridge.size()) return;
            harness[0] = bridge.get(which).id;
            afterPick.run();
        });
    }

    private static TextView label(Context c, String text, int color) {
        TextView t = new TextView(c);
        t.setText(text);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, LABEL_SP);
        t.setTypeface(OxFonts.regular(c));
        t.setTextColor(color);
        t.setIncludeFontPadding(false);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(c, GAP);
        lp.bottomMargin = dp(c, 6);
        t.setLayoutParams(lp);
        return t;
    }

    private static EditText field(Context c, @Nullable String value, String hint,
                                  int bg, int fg, int muted) {
        EditText e = OxInput.raw(c);
        e.setText(value == null ? "" : value);
        e.setHint(hint);
        e.setHintTextColor(muted);
        e.setTextColor(fg);
        e.setTextSize(TypedValue.COMPLEX_UNIT_SP, FIELD_SP);
        e.setTypeface(OxFonts.regular(c));
        e.setIncludeFontPadding(false);
        e.setSingleLine(true);
        e.setPadding(dp(c, 14), 0, dp(c, 14), 0);
        android.graphics.drawable.GradientDrawable d =
                new android.graphics.drawable.GradientDrawable();
        d.setShape(android.graphics.drawable.GradientDrawable.RECTANGLE);
        d.setColor(bg);
        d.setCornerRadius(dp(c, 12));
        e.setBackground(d);
        return e;
    }

    /**
     * 把能力状态写成给人看的几行。
     *
     * <p>四态分开写：没配置、没探测、失败、就绪。失败带原因，就绪只写
     * 握手真的说了的项——没说的写「不支持」，不猜。
     */
    @NonNull
    private static String describeCapability(@NonNull org.telegram.ox.OxHarnessCapability capability) {
        StringBuilder sb = new StringBuilder();
        switch (capability.state) {
            case UNCONFIGURED:
                sb.append("状态：未配置（没有桥接地址）");
                return sb.toString();
            case UNPROBED:
                sb.append("状态：未探测");
                return sb.toString();
            case FAILED:
                sb.append("状态：失败");
                if (!capability.error.isEmpty()) sb.append(" · ").append(capability.error);
                return sb.toString();
            case READY:
                break;
        }
        sb.append("状态：就绪\n");
        sb.append("协议版本：").append(capability.protocolVersion.isEmpty()
                ? "桥接未报告" : capability.protocolVersion).append('\n');
        sb.append("compact：").append("none".equals(capability.compact)
                ? "不支持" : capability.compact).append('\n');
        sb.append("续轮：").append(capability.resume ? "支持" : "不支持").append('\n');
        sb.append("非文本事件：").append(capability.nonTextEvents ? "支持" : "不支持");
        return sb.toString();
    }

    private static TextView button(Context c, String text, int bg, int fg) {
        TextView t = new TextView(c);
        t.setText(text);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, FIELD_SP);
        t.setTypeface(OxFonts.medium(c));
        t.setTextColor(fg);
        t.setIncludeFontPadding(false);
        t.setGravity(Gravity.CENTER);
        android.graphics.drawable.GradientDrawable d =
                new android.graphics.drawable.GradientDrawable();
        d.setShape(android.graphics.drawable.GradientDrawable.RECTANGLE);
        d.setColor(bg);
        d.setCornerRadius(dp(c, 12));
        t.setBackground(d);
        t.setClickable(true);
        t.setContentDescription("配置项");
        t.setFocusable(true);
        return t;
    }

    /**
     * 一行参数：左边名字和说明，右边数值输入器。
     *
     * <p>「留空继承」不是靠空字符串判断，而是靠 0：0 表示不覆盖，非 0
     * 才写进请求。这样用户清空输入框等于恢复继承，行为可预期。
     */
    @NonNull
    private static LinearLayout paramRow(@NonNull android.app.Activity activity,
                                         @NonNull String name, @NonNull String hint,
                                         @NonNull org.telegram.ox.ui.component.OxNumberField field,
                                         boolean overridden) {
        LinearLayout row = new LinearLayout(activity);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(android.view.Gravity.CENTER_VERTICAL);

        LinearLayout texts = new LinearLayout(activity);
        texts.setOrientation(LinearLayout.VERTICAL);
        TextView title = new TextView(activity);
        title.setText(name);
        title.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 14);
        title.setTypeface(org.telegram.ox.ui.font.OxFonts.regular(activity));
        title.setIncludeFontPadding(false);
        texts.addView(title, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        // B-10：hint 可以为空——参数型条目（滑块/数字输入）不加副标题。
        //
        // 只有两种情况保留：开关类（解释开启后果）、有硬限制的
        // （如「0–2」「0 = 不发」）。纯说明性的副标题删掉。
        if (hint != null && !hint.isEmpty()) {
            TextView sub = new TextView(activity);
            sub.setText(hint);
            sub.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 11);
            sub.setTypeface(org.telegram.ox.ui.font.OxFonts.regular(activity));
            sub.setIncludeFontPadding(false);
            texts.addView(sub, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }
        row.addView(texts, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        row.addView(field, new LinearLayout.LayoutParams(
                Math.round(110 * activity.getResources().getDisplayMetrics().density),
                ViewGroup.LayoutParams.WRAP_CONTENT));
        return row;
    }

    /** Provider 预设的显示名；未知 id 原样显示。 */
    @NonNull
    private static String providerLabel(@NonNull String id) {
        for (org.telegram.ox.OxProviderPreset preset : org.telegram.ox.OxProviderPreset.ALL) {
            if (preset.id.equals(id)) return preset.name;
        }
        return id;
    }

    private static LinearLayout.LayoutParams fieldLp(Context c) {
        return new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, Math.max(dp(c, FIELD_H),Math.round(22*c.getResources().getDisplayMetrics().scaledDensity)+dp(c,20)));
    }

    private static int dp(Context c, float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, c.getResources().getDisplayMetrics()));
    }

    /** B-08：鉴权方式的中文标签。 */
    @NonNull
    private static String authLabelOf(@NonNull String key) {
        switch (key) {
            case "header": return "\u81ea\u5b9a\u4e49\u8bf7\u6c42\u5934\u540d";
            case "custom": return "\u81ea\u5b9a\u4e49\u8bf7\u6c42\u5934";
            case "none": return "\u4e0d\u9274\u6743";
            case "bearer":
            default: return "Bearer Token";
        }
    }
}
