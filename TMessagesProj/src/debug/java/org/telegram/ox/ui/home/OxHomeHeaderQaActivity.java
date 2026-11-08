package org.telegram.ox.ui.home;

import android.app.Activity;
import android.content.Context;
import android.content.ContextWrapper;
import android.content.pm.ActivityInfo;
import android.graphics.Rect;
import android.os.Bundle;
import android.os.SystemClock;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.ox.ui.shell.OxInsets;
import org.telegram.ox.ui.shell.OxMaterialScene;
import org.telegram.ox.ui.skin.SkinEngine;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;

/** Uses the production homepage and dispatches touches through its actual view tree. */
public final class OxHomeHeaderQaActivity extends Activity {
    private OxHomeView home;
    private OxMaterialScene scene;
    private Context isolated;
    private final JSONArray checks = new JSONArray();
    private final JSONObject bounds = new JSONObject();
    private int cards, more;
    private String persistedBefore;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        setRequestedOrientation(getIntent().getBooleanExtra("landscape", false)
                ? ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE : ActivityInfo.SCREEN_ORIENTATION_PORTRAIT);
        getWindow().setWindowAnimations(0);
        org.telegram.ox.ui.settings.OxSettingsActivity.loadSkinIfNeeded(this);
        SkinEngine.setDark(!getIntent().getBooleanExtra("light", false));
        android.view.ContextThemeWrapper themed = new android.view.ContextThemeWrapper(this, getTheme());
        android.content.res.Configuration config = new android.content.res.Configuration(getResources().getConfiguration());
        config.fontScale = getIntent().getFloatExtra("font", 1);
        themed.applyOverrideConfiguration(config);
        persistedBefore = getSharedPreferences("ox_home_cards", MODE_PRIVATE).getString("layout", null);
        isolated = new ContextWrapper(themed) {
            @Override public android.content.SharedPreferences getSharedPreferences(String name, int mode) {
                return super.getSharedPreferences("ox_home_cards".equals(name) ? "ox_header_qa_cards" : name, mode);
            }
        };
        ArrayList<OxCardStore.Entry> seed = new ArrayList<>();
        for (int i = 0; i < 12; i++) seed.add(new OxCardStore.Entry("notes@qa-header-" + i,
                i == 0 ? OxCardSize.fromKey("2x1") : OxCardSize.fromKey("1x1"), false));
        OxCardStore.save(isolated, seed);
        scene = new OxMaterialScene(this, "home");
        setContentView(scene);
        OxInsets.edgeToEdge(this);
        OxInsets.applyTop(scene);
        home = new OxHomeView(isolated);
        scene.addView(home, new FrameLayout.LayoutParams(-1, -1));
        home.setOnCard(id -> cards++);
        home.setOnMore(() -> more++);
        home.setOnEdit(() -> home.setEditing(true));
        home.postDelayed(this::run, 900);
    }

    private void run() {
        View header = home.findViewWithTag("home-header");
        View title = home.findViewWithTag("home-title");
        View moreButton = home.findViewWithTag("more");
        ScrollView scroll = scroll(home);
        View first = home.findViewWithTag("wrap:notes@qa-header-0");
        check("scroll viewport begins at page top", rect(scroll).top == rect(home).top);
        check("full width header has no background", header.getBackground() == null);
        check("resting first card clears controls", rect(first).top >= rect(header).bottom + dp(10));
        check("title protection stays local", title.getBackground() != null && title.getWidth() < home.getWidth() / 3);
        check("title and more have separate bounds", !Rect.intersects(rect(title), rect(moreButton)));
        check("more target remains at least 44dp", moreButton.getWidth() >= dp(44) && moreButton.getHeight() >= dp(44));
        View edit = home.findViewWithTag("edit");
        TextView editLabel = home.findViewWithTag("editLabel");
        check("floating edit text fits intrinsic width", editLabel.getWidth() >= editLabel.getPaint().measureText(editLabel.getText().toString()) - 1);
        check("floating edit keeps horizontal breathing room", edit.getPaddingLeft() >= dp(14) && edit.getPaddingRight() >= dp(14));
        check("floating edit grows around text height", edit.getHeight() >= editLabel.getHeight() + dp(16));
        check("floating edit stays within viewport", rect(edit).left >= rect(home).left && rect(edit).right <= rect(home).right);
        scroll.scrollTo(0, first.getTop() - (rect(header).centerY() - rect(home).top) + dp(16));
        home.postDelayed(() -> {
            check("real card occupies header band after scroll", Rect.intersects(rect(first), rect(header)));
            Rect visible = new Rect();
            check("card is visibly unclipped inside header band", first.getGlobalVisibleRect(visible) && visible.top < rect(header).bottom);
            int x = (rect(title).right + rect(moreButton).left) / 2;
            int y = rect(header).centerY();
            tap(x, y);
            putBounds("scrolled_card", first);
            putBounds("header", header);
            putBounds("title", title);
            putBounds("more", moreButton);
            // View posts PerformClick after ACTION_UP; observe its callback on
            // the next UI turn rather than asserting synchronously in dispatch.
            home.postDelayed(() -> {
                check("blank header gap passes touch to real card", cards == 1 && more == 0);
                tap(rect(moreButton).centerX(), rect(moreButton).centerY());
                home.postDelayed(() -> {
                    check("more lens receives only its own touch", more == 1 && cards == 1);
                    editChecks(header, title);
                }, 150);
            }, 150);
        }, 300);
    }

    private void editChecks(View header, View title) {
            home.setEditing(true);
            home.postDelayed(() -> {
                View actions = home.findViewWithTag("edit-actions");
                TextView save = home.findViewWithTag("done");
                View add = home.findViewWithTag("add-card");
                check("edit actions clear title", !Rect.intersects(rect(title), rect(actions)));
                check("edit actions fit viewport", rect(actions).right <= rect(home).right && rect(actions).left >= rect(home).left);
                check("save text has horizontal breathing room", save.getWidth() >= save.getPaint().measureText(save.getText().toString()) + dp(24));
                check("edit controls retain touch height", save.getHeight() >= dp(44) && add.getHeight() >= dp(44));
                check("edit controls remain fully inside header", rect(header).contains(rect(actions)));
                putBounds("edit_actions", actions);
                home.discardEditing();
                home.postDelayed(this::save, 400);
            }, 700);
    }

    private ScrollView scroll(View v) {
        if (v instanceof ScrollView) return (ScrollView) v;
        if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
            ScrollView found = scroll(((ViewGroup) v).getChildAt(i));
            if (found != null) return found;
        }
        return null;
    }
    private Rect rect(View v) { int[] at = new int[2]; v.getLocationOnScreen(at); return new Rect(at[0], at[1], at[0]+v.getWidth(), at[1]+v.getHeight()); }
    private int dp(float v) { return Math.round(v * getResources().getDisplayMetrics().density); }
    private void tap(int x, int y) {
        int[] at = new int[2]; home.getLocationOnScreen(at);
        long now = SystemClock.uptimeMillis();
        for (int action : new int[]{MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP}) {
            MotionEvent event = MotionEvent.obtain(now, now + (action == MotionEvent.ACTION_UP ? 30 : 0), action, x-at[0], y-at[1], 0);
            home.dispatchTouchEvent(event); event.recycle();
        }
    }
    private void check(String name, boolean pass) { try { checks.put(new JSONObject().put("name", name).put("pass", pass)); } catch (Exception e) { throw new RuntimeException(e); } }
    private void putBounds(String name, View v) { try { Rect r=rect(v); bounds.put(name, new JSONArray(new int[]{r.left,r.top,r.right,r.bottom})); } catch (Exception e) { throw new RuntimeException(e); } }
    private void save() {
        try {
            check("real user layout is untouched", java.util.Objects.equals(persistedBefore, getSharedPreferences("ox_home_cards", MODE_PRIVATE).getString("layout", null)));
            File dir = new File(getFilesDir(), "ox-header-qa"); dir.mkdirs();
            try (FileOutputStream out = new FileOutputStream(new File(dir, "state.json"))) {
                out.write(new JSONObject().put("nonce", getIntent().getStringExtra("nonce"))
                        .put("font", isolated.getResources().getConfiguration().fontScale)
                        .put("orientation", getResources().getConfiguration().orientation)
                        .put("card_clicks", cards).put("more_clicks", more)
                        .put("bounds", bounds).put("checks", checks).toString().getBytes(StandardCharsets.UTF_8));
                out.getFD().sync();
            }
        } catch (Exception e) { throw new RuntimeException(e); }
    }
}
