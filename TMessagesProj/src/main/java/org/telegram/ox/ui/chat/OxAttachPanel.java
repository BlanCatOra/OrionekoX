package org.telegram.ox.ui.chat;

import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import org.telegram.ox.ui.shell.OxMorphMenu;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

import java.util.ArrayList;
import java.util.List;

/**
 * 附件面板。九类入口，每类一个图标。
 *
 * <p>选完文件后通过回调返回类型和 Uri，由调用方组装 {@code MessagePayload}。
 */
public class OxAttachPanel {

    /** 一类附件。 */
    public static final class Kind {
        @NonNull public final String id;
        @NonNull public final String icon;
        @NonNull public final String label;
        @NonNull public final String mime;

        public Kind(@NonNull String id, @NonNull String icon, @NonNull String label,
                    @NonNull String mime) {
            this.id = id;
            this.icon = icon;
            this.label = label;
            this.mime = mime;
        }
    }

    /** 选择回调。 */
    public interface OnPick {
        void onPick(@NonNull Kind kind);
        /** 不需要文件的类型（位置、联系人）。 */
        void onPickNoFile(@NonNull String kind);
    }

    /** 九类入口。 */
    @NonNull
    public static List<Kind> kinds() {
        List<Kind> out = new ArrayList<>();
        out.add(new Kind("photo", "image", "照片", "image/*"));
        out.add(new Kind("video", "video", "视频", "video/*"));
        out.add(new Kind("file", "file", "文件", "*/*"));
        out.add(new Kind("location", "location", "位置", ""));
        out.add(new Kind("contact", "contact", "联系人", ""));
        out.add(new Kind("music", "music", "音乐", "audio/*"));
        out.add(new Kind("voice", "mic", "语音", ""));
        out.add(new Kind("sticker", "sticker", "贴纸", "image/*"));
        out.add(new Kind("animation", "video", "动态图", "image/*"));
        return out;
    }

    @NonNull private final Context context;
    @Nullable private OxMorphMenu popup;

    public OxAttachPanel(@NonNull Context context) {
        this.context = context;
    }

    /** 显示面板。 */
    /**
     * F-01：构建面板内容，交给 {@code OxChatView.showPanel()} 挂到输入法位置。
     *
     * <p>和 {@link #show} 的区别：show() 走 OxMorphMenu 从锚点展开的浮动卡片，
     * 会盖在输入框上方；buildContent() 返回一个普通 View，由宿主放进
     * panelHost，占住输入法原来的位置——和微信/Telegram 一致。
     */
    @NonNull
    public View buildContent(@NonNull OnPick listener) {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int text = page.color("foreground", 0xFF000000);
        int secondary = page.color("secondary", 0xFF888888);

        LinearLayout grid = new LinearLayout(context);
        grid.setOrientation(LinearLayout.VERTICAL);
        grid.setPadding(dp(12), dp(8), dp(12), dp(12));

        LinearLayout header = new LinearLayout(context);
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(12), 0, 0, dp(4));
        TextView title = new TextView(context);
        title.setText("添加附件");
        title.setTextSize(17);
        title.setTypeface(null, android.graphics.Typeface.BOLD);
        title.setTextColor(text);
        header.addView(title, new LinearLayout.LayoutParams(0, -2, 1));
        ImageView close = org.telegram.ox.ui.shell.OxAction.icon(
                context, "close", "关闭附件菜单", org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        header.addView(close, new LinearLayout.LayoutParams(dp(44), dp(44)));
        close.setOnClickListener(v -> {
            if (onRequestClose != null) onRequestClose.run();
        });
        grid.addView(header);

        List<Kind> all = kinds();
        for (int i = 0; i < all.size(); i += 3) {
            LinearLayout row = new LinearLayout(context);
            row.setOrientation(LinearLayout.HORIZONTAL);
            for (int j = i; j < Math.min(i + 3, all.size()); j++) {
                row.addView(buildCell(all.get(j), text, secondary, listener),
                        new LinearLayout.LayoutParams(0,
                                dp(64 + Math.max(1f, context.getResources()
                                        .getConfiguration().fontScale) * 22), 1f));
            }
            grid.addView(row, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }

        ScrollView scroll = new ScrollView(context);
        scroll.setFillViewport(false);
        scroll.addView(grid);
        return scroll;
    }

    /** F-01：面板里的关闭按钮要通知宿主收面板。 */
    @Nullable private Runnable onRequestClose;

    /** 设置关闭回调。 */
    public void setOnRequestClose(@Nullable Runnable action) {
        onRequestClose = action;
    }

    public void show(@NonNull View anchor, @NonNull OnPick listener) {
        // 收起动画期间再点：反转，不是再 dismiss 一次。
        //
        // 原来只要 isShowing() 就 dismiss——用户手快点两下，第二下被
        // 当成「再关一次」，面板继续收完，得点第三下才开。现在收起中
        // 再点走 show() 的反转分支，从当前进度往回展开。
        if(popup!=null && popup.isShowing()){
            if (popup.isClosing()) popup.show();
            else popup.dismiss();
            return;
        }

        // 先收键盘再开面板（D03）。
        //
        // 原来不收：键盘弹出时点「+」，面板和键盘同时占屏——面板吃掉上半屏、
        // 键盘吃掉下半屏，输入胶囊被夹在中间，两边都挤。用户还得手动收键盘。
        // 实测 mInputShown 一直是 true。
        // 收键盘是异步的——hide(ime) 只是发个请求，键盘还在。
        // 面板立刻 show() 会按「键盘占着下半屏」的尺寸算位置，算完键盘才收，
        // 面板就落在屏幕外（实测键盘开着时点「+」，面板 0 个元素）。
        // 延一帧等键盘真的收下去再开。
        // 不判断键盘在不在——直接收 + 延一帧再开。
        //
        // 判据不可靠：getWindowVisibleDisplayFrame 在聊天页拿不到正确值
        // （实测键盘明明开着，判成 false，面板还是按错误尺寸算位置）。
        // 统一走「收键盘 → 等 150ms → 开面板」，键盘没开时这 150ms 用户
        // 感知不到，键盘开着时正好等它收完。
        hideIme(anchor);
        anchor.postDelayed(() -> openPanel(anchor, listener), 150);
    }

    /** 真正建面板并显示。 */
    private void openPanel(@NonNull View anchor, @NonNull OnPick listener) {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int text = page.color("foreground", 0xFF000000);
        int secondary = page.color("secondary", 0xFF888888);

        LinearLayout grid = new LinearLayout(context);
        grid.setOrientation(LinearLayout.VERTICAL);
        grid.setPadding(dp(12), dp(8), dp(12), dp(12));
        LinearLayout body=new LinearLayout(context);body.setOrientation(LinearLayout.VERTICAL);body.setPadding(dp(8),dp(8),dp(8),dp(8));
        LinearLayout header=new LinearLayout(context);header.setGravity(Gravity.CENTER_VERTICAL);header.setPadding(dp(12),0,0,dp(4));
        TextView title=new TextView(context);title.setText("添加附件");title.setTextSize(17);title.setTypeface(null,android.graphics.Typeface.BOLD);title.setTextColor(text);
        header.addView(title,new LinearLayout.LayoutParams(0,-2,1));
        ImageView close=org.telegram.ox.ui.shell.OxAction.icon(context,"close","关闭附件菜单",org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        header.addView(close,new LinearLayout.LayoutParams(dp(44),dp(44)));close.setOnClickListener(v->dismiss());
        body.addView(header);ScrollView scroll=new ScrollView(context);scroll.setFillViewport(false);scroll.addView(grid);body.addView(scroll,new LinearLayout.LayoutParams(-1,-2,1));

        List<Kind> all = kinds();
        // 每行 3 个
        for (int i = 0; i < all.size(); i += 3) {
            LinearLayout row = new LinearLayout(context);
            row.setOrientation(LinearLayout.HORIZONTAL);
            for (int j = i; j < Math.min(i + 3, all.size()); j++) {
                row.addView(buildCell(all.get(j), text, secondary, listener),
                        new LinearLayout.LayoutParams(0, dp(64+Math.max(1f,context.getResources().getConfiguration().fontScale)*22), 1f));
            }
            grid.addView(row, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }

        // A single live lens grows out of the attachment capsule. Scroll on short/large-font viewports.
        popup=new OxMorphMenu(anchor,body,340);popup.show();
    }

    /**
     * 收起输入法。
     *
     * <p>面板要占下半屏，键盘也在下半屏——两者只能留一个。收键盘用
     * WindowInsetsController，拿不到就退回 InputMethodManager。
     */
    private void hideIme(@NonNull View anchor) {
        try {
            android.view.WindowInsetsController c = null;
            android.view.Window window = null;
            if (context instanceof android.app.Activity) {
                window = ((android.app.Activity) context).getWindow();
            }
            if (window != null) c = window.getInsetsController();
            if (c != null) {
                c.hide(android.view.WindowInsets.Type.ime());
                return;
            }
            android.view.inputmethod.InputMethodManager imm =
                    (android.view.inputmethod.InputMethodManager) context
                            .getSystemService(android.content.Context.INPUT_METHOD_SERVICE);
            if (imm != null) {
                android.os.IBinder token = anchor.getWindowToken();
                if (token != null) imm.hideSoftInputFromWindow(token, 0);
            }
        } catch (Throwable t) {
            org.telegram.ox.OxLog.ignorable("OxAttachPanel", "收键盘失败", t);
        }
    }

    @NonNull
    private View buildCell(@NonNull Kind kind, int textColor, int secondaryColor,
                           @NonNull OnPick listener) {
        LinearLayout cell = new LinearLayout(context);
        cell.setOrientation(LinearLayout.VERTICAL);
        cell.setGravity(Gravity.CENTER);
        cell.setClickable(true);
        cell.setContentDescription("附件："+kind.label);
        cell.setFocusable(true);

        ImageView icon = new ImageView(context);
        OxIconDrawable d = new OxIconDrawable(OxIcons.get(kind.icon));
        d.tint(textColor);
        icon.setImageDrawable(d);
        cell.addView(icon, new LinearLayout.LayoutParams(dp(28), dp(28)));

        TextView tv = new TextView(context);
        tv.setText(kind.label);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
        tv.setTextColor(secondaryColor);
        tv.setGravity(Gravity.CENTER);
        tv.setPadding(0, dp(6), 0, 0);
        cell.addView(tv);

        cell.setOnClickListener(v -> {
            // F-03：popup 只在 show() 路径（OxMorphMenu 浮层）里存在。
            // buildContent() 走的是 panelHost，popup 是 null——原来这里
            // `if(popup!=null)` 一判，点击就什么都不做（实测点「照片」
            // 毫无反应，logcat 里 cell 的 clickable 是 true 但没回调）。
            // 改成：有 popup 就先收浮层再回调，没有就直接回调。
            Runnable action = () -> {
                if (kind.mime.isEmpty()) listener.onPickNoFile(kind.id);
                else listener.onPick(kind);
            };
            if (popup != null) popup.dismissThen(action);
            else action.run();
        });
        org.telegram.ox.ui.motion.OxMotion.press(cell);

        return cell;
    }

    public boolean isShowing(){return popup!=null&&popup.isShowing();}

    public void dismiss() {
        if(popup!=null)popup.dismiss();
    }

    public void dispose(){if(popup!=null)popup.dispose();popup=null;}

    /** 造一个文件选择 Intent。 */
    @NonNull
    public static Intent pickerIntent(@NonNull Kind kind) {
        Intent i = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        i.setType(kind.mime);
        i.addCategory(Intent.CATEGORY_OPENABLE);
        i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION);
        return i;
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, context.getResources().getDisplayMetrics()));
    }
}
