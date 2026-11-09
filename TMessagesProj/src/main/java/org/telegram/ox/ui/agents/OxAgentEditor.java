package org.telegram.ox.ui.agents;

import android.app.AlertDialog;
import android.content.Context;
import android.text.InputType;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxAgent;

/**
 * Agent 编辑：名字、头像、provider、sampling、tool policy。
 *
 * <p>按 {@code 04-项目现状.md} 列的缺口补齐。
 */
public final class OxAgentEditor {

    /** 编辑结果。 */
    public static final class Result {
        public String name;
        public String avatar;
        public String provider;
        public float temperature;
        public int maxTokens;
        public String toolPolicy;
    }

    /** 保存回调。 */
    public interface OnSave {
        boolean onSave(@NonNull Result result);
    }

    private OxAgentEditor() {
    }

    /** 弹编辑框。 */
    public static void show(@NonNull Context context, @NonNull String agentId,
                            @Nullable Result initial, @NonNull OnSave onSave) {
        Result r = initial != null ? initial : new Result();
        if (r.name == null) r.name = agentId;
        if (initial == null) r.temperature = 0.7f;
        if (initial == null) r.maxTokens = 4096;
        if (r.toolPolicy == null) r.toolPolicy = "ask";

        ScrollView scroll = new ScrollView(context);
        LinearLayout col = new LinearLayout(context);
        col.setOrientation(LinearLayout.VERTICAL);
        col.setPadding(dp(context, 20), dp(context, 20), dp(context, 20), dp(context, 28));

        EditText name = field(context, "名字", r.name, false);
        addField(col,name);

        EditText avatar = field(context, "头像（emoji 或路径）", r.avatar == null ? "" : r.avatar, false);
        addField(col,avatar);

        // Provider、Temperature、Max tokens 已移到「设定文件 › 高级设置」（E03）。
        // 这里只留资料本身：名字、头像、工具策略。
        // 两处都能改同一组参数，用户不知道哪个生效。

        EditText policy = field(context, "工具策略（按工具配置）",
                r.toolPolicy, false);
        addField(col,policy);
        policy.setEnabled(false);policy.setContentDescription("工具策略，只读；保留现有逐项权限");

        scroll.addView(col);

        if (!(context instanceof android.app.Activity)) return;
        // Agent 编辑有 6 个字段，一屏放不下，用 L3 全屏覆盖而不是居中卡片。
        // 居中卡片在字段多时会把按钮挤出屏幕。
        android.app.Dialog dialog=org.telegram.ox.ui.component.OxDialog.fullScreenValidated(
                (android.app.Activity) context,
                "编辑 Agent", scroll, "保存",
                () -> {
                    String displayName=name.getText().toString().trim();
                    if(displayName.isEmpty()){org.telegram.ox.ui.shell.OxPresentation.fieldError(name,"请输入名字");return false;}
                    // 生成参数不在这个编辑器里改了，原样带回，不覆盖。
                    // 真正改它们的地方是「设定文件 › 高级设置」。
                    String toolPolicy=policy.getText().toString().trim();
                    Result out=new Result();out.name=displayName;out.avatar=avatar.getText().toString().trim();
                    out.provider=r.provider;out.temperature=r.temperature;
                    out.maxTokens=r.maxTokens;out.toolPolicy=toolPolicy;
                    return onSave.onSave(out);
                });
        android.view.View save=dialog.getWindow().getDecorView().findViewWithTag("dialog-action");
        EditText[] fields={name,avatar,policy};String[] original=new String[fields.length];
        for(int i=0;i<fields.length;i++)original[i]=fields[i].getText().toString();
        if(save!=null){save.setEnabled(initial==null);
            android.text.TextWatcher watcher=new android.text.TextWatcher(){
                public void beforeTextChanged(CharSequence s,int start,int count,int after){}
                public void onTextChanged(CharSequence s,int start,int before,int count){boolean changed=initial==null;
                    for(int i=0;i<fields.length;i++)changed|=!original[i].equals(fields[i].getText().toString());save.setEnabled(changed);}
                public void afterTextChanged(android.text.Editable value){}
            };for(EditText field:fields)field.addTextChangedListener(watcher);
        }
    }

    private static void addField(LinearLayout col,EditText field){
        Context context=col.getContext();TextView label=(TextView)field.getTag();
        label.setTextColor(org.telegram.ox.ui.shell.OxMaterial.muted(org.telegram.ox.ui.skin.SkinEngine.isDark()));
        label.setPadding(0,dp(context,18),0,dp(context,8));col.addView(label);
        LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,-2);lp.bottomMargin=dp(context,4);
        field.setMinHeight(dp(context,48));field.setContentDescription(label.getText());col.addView(field,lp);
    }

    @NonNull
    private static EditText field(@NonNull Context context, @NonNull String label,
                                  @NonNull String value, boolean numeric) {
        LinearLayout wrap = new LinearLayout(context);
        wrap.setOrientation(LinearLayout.VERTICAL);

        TextView tv = new TextView(context);
        tv.setText(label);
        tv.setTextSize(12);
        tv.setPadding(0, dp(context, 12), 0, dp(context, 4));

        EditText et = new EditText(context);
        et.setText(value);
        et.setSingleLine(true);
        if (numeric) {
            et.setInputType(InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_FLAG_DECIMAL);
        }

        // 返回 EditText，但 label 要挂上去——用 tag 存
        et.setTag(tv);
        et.setHint(label);
        return et;
    }

    private static int dp(@NonNull Context context, float v) {
        return Math.round(android.util.TypedValue.applyDimension(
                android.util.TypedValue.COMPLEX_UNIT_DIP, v,
                context.getResources().getDisplayMetrics()));
    }
}
