package com.veradroid.mini;

import android.app.Activity;
import android.app.Dialog;
import android.content.Context;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.ClipDrawable;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.LayerDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.Window;
import android.view.WindowManager;
import android.widget.LinearLayout;
import android.widget.SeekBar;
import android.widget.TextView;
import android.widget.Toast;

/**
 * Mini 自己的界面里不再出现安卓原生的样子（灰色圆角 Toast、Material 对话框、蓝绿色滑块）：统一成和面板按钮一样的
 * 墨水屏风格——白底、2dp 黑框、方角、粗体字，选中 / 按下用黑底白字。没有动画、没有阴影。
 */
final class InkUi {
    private InkUi() { }

    static int dp(Context c, float v) { return (int) (v * c.getResources().getDisplayMetrics().density + 0.5f); }

    static GradientDrawable box(Context c, boolean filled, int strokeDp) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(filled ? Color.BLACK : Color.WHITE);
        g.setStroke(dp(c, strokeDp), Color.BLACK);
        g.setCornerRadius(dp(c, 10));   // 圆角细框，和完整版桌面一致
        return g;
    }

    // ------------------------------------------------------------------ 提示

    /** 代替 Toast.makeText：黑框白底方角的一条提示（还是 Toast 窗口，只换了样子）。 */
    static void toast(Context c, String msg, boolean longer) {
        try {
            TextView t = new TextView(c);
            t.setText(msg);
            t.setTextColor(Color.BLACK);
            t.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
            t.setTypeface(Typeface.DEFAULT_BOLD);
            t.setGravity(Gravity.CENTER);
            t.setPadding(dp(c, 16), dp(c, 12), dp(c, 16), dp(c, 12));
            t.setBackground(box(c, false, 2));
            t.setMaxWidth(c.getResources().getDisplayMetrics().widthPixels - dp(c, 48));
            Toast to = new Toast(c.getApplicationContext());
            to.setView(t);
            to.setDuration(longer ? Toast.LENGTH_LONG : Toast.LENGTH_SHORT);
            to.setGravity(Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL, 0, dp(c, 72));
            to.show();
        } catch (Throwable e) {
            Toast.makeText(c, msg, longer ? Toast.LENGTH_LONG : Toast.LENGTH_SHORT).show();
        }
    }

    // ------------------------------------------------------------------ 对话框

    interface OnPick { void pick(int which); }

    /** 代替 AlertDialog：标题（粗体 + 下面一道粗黑线）、正文或单选列表、底部一两个方块按钮。 */
    static final class Builder {
        private final Activity a;
        private String title, message, negative, positive;
        private Runnable negAction, posAction;
        private String[] items; private int checked = -1; private OnPick pick;
        Builder(Activity a) { this.a = a; }
        Builder title(String s) { title = s; return this; }
        Builder message(String s) { message = s; return this; }
        private boolean scroll;
        Builder scrollable() { scroll = true; return this; }
        Builder items(String[] s, int checked, OnPick p) { items = s; this.checked = checked; pick = p; return this; }
        Builder negative(String s, Runnable r) { negative = s; negAction = r; return this; }
        Builder positive(String s, Runnable r) { positive = s; posAction = r; return this; }

        Dialog show() {
            if (a == null || a.isFinishing()) return null;
            final Dialog d = new Dialog(a);
            d.requestWindowFeature(Window.FEATURE_NO_TITLE);
            LinearLayout root = new LinearLayout(a);
            root.setOrientation(LinearLayout.VERTICAL);
            root.setBackground(box(a, false, 2));
            int pad = dp(a, 18);
            root.setPadding(pad, pad, pad, dp(a, 14));
            if (title != null) {
                TextView t = text(a, title, 20, true);
                root.addView(t);
                View rule = new View(a);
                rule.setBackgroundColor(Color.BLACK);
                LinearLayout.LayoutParams rl = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(a, 3));
                rl.topMargin = dp(a, 8); rl.bottomMargin = dp(a, 10);
                root.addView(rule, rl);
            }
            if (message != null) {
                TextView m = text(a, message, 16, false);
                m.setLineSpacing(0, 1.2f);
                if (scroll) {
                    // 长内容（统计页）：放进能翻的框里，高度最多屏幕的 65%，底下的按钮不会被挤出屏幕
                    android.widget.ScrollView sv = new android.widget.ScrollView(a);
                    sv.setVerticalScrollBarEnabled(true);
                    sv.setOverScrollMode(View.OVER_SCROLL_NEVER);
                    sv.addView(m);
                    int dw = Math.min(a.getResources().getDisplayMetrics().widthPixels - dp(a, 40), dp(a, 520)) - dp(a, 36);
                    m.measure(View.MeasureSpec.makeMeasureSpec(Math.max(1, dw), View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED));
                    int maxH = (int) (a.getResources().getDisplayMetrics().heightPixels * 0.65f);
                    root.addView(sv, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT,
                            m.getMeasuredHeight() > maxH ? maxH : LinearLayout.LayoutParams.WRAP_CONTENT));
                } else {
                    root.addView(m);
                }
            }
            if (items != null) {
                for (int i = 0; i < items.length; i++) {
                    final int w = i;
                    TextView it = text(a, (i == checked ? "●  " : "○  ") + items[i], 17, i == checked);
                    it.setPadding(dp(a, 10), dp(a, 12), dp(a, 10), dp(a, 12));
                    if (i == checked) { it.setBackgroundColor(Color.BLACK); it.setTextColor(Color.WHITE); }
                    it.setOnClickListener(new View.OnClickListener() { @Override public void onClick(View v) {
                        d.dismiss();
                        if (pick != null) pick.pick(w);
                    } });
                    LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
                    lp.topMargin = dp(a, 4);
                    root.addView(it, lp);
                }
            }
            if (negative != null || positive != null) {
                LinearLayout row = new LinearLayout(a);
                row.setOrientation(LinearLayout.HORIZONTAL);
                LinearLayout.LayoutParams rp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
                rp.topMargin = dp(a, 16);
                if (negative != null) row.addView(button(a, negative, false, d, negAction), weight());
                if (positive != null) {
                    LinearLayout.LayoutParams lp = weight();
                    if (negative != null) lp.leftMargin = dp(a, 10);
                    row.addView(button(a, positive, true, d, posAction), lp);
                }
                root.addView(row, rp);
            }
            d.setContentView(root);
            Window win = d.getWindow();
            if (win != null) {
                win.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
                win.setWindowAnimations(0);
                win.setDimAmount(0f);   // 墨水屏上不压暗背景（压暗 = 整屏多刷一次灰）
                WindowManager.LayoutParams lp = win.getAttributes();
                lp.width = Math.min(a.getResources().getDisplayMetrics().widthPixels - dp(a, 40), dp(a, 520));
                win.setAttributes(lp);
            }
            d.show();
            return d;
        }

        private static LinearLayout.LayoutParams weight() { return new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f); }
        private static TextView button(final Context c, String label, boolean filled, final Dialog d, final Runnable r) {
            TextView b = text(c, label, 16, true);
            b.setGravity(Gravity.CENTER);
            b.setPadding(dp(c, 8), dp(c, 11), dp(c, 8), dp(c, 11));
            b.setBackground(box(c, filled, 2));
            if (filled) b.setTextColor(Color.WHITE);
            b.setOnClickListener(new View.OnClickListener() { @Override public void onClick(View v) { d.dismiss(); if (r != null) r.run(); } });
            return b;
        }
    }

    static TextView text(Context c, String s, float sp, boolean bold) {
        TextView t = new TextView(c);
        t.setText(s);
        t.setTextColor(Color.BLACK);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        if (bold) t.setTypeface(Typeface.DEFAULT_BOLD);
        return t;
    }

    // ------------------------------------------------------------------ 滑块

    /** 给 SeekBar 换墨水屏外观：白底黑框的轨道、实心黑的进度、黑色方块拖块。逻辑不动。 */
    static void styleSeekBar(Context c, SeekBar sb) {
        int h = dp(c, 14);
        GradientDrawable track = box(c, false, 2);
        track.setSize(dp(c, 100), h);
        GradientDrawable fill = new GradientDrawable();
        fill.setColor(Color.BLACK);
        fill.setSize(dp(c, 100), h);
        fill.setCornerRadius(dp(c, 7));
        ClipDrawable clip = new ClipDrawable(fill, Gravity.LEFT, ClipDrawable.HORIZONTAL);
        LayerDrawable ld = new LayerDrawable(new Drawable[] { track, clip });
        ld.setId(0, android.R.id.background);
        ld.setId(1, android.R.id.progress);
        sb.setProgressDrawable(ld);
        GradientDrawable thumb = new GradientDrawable();
        thumb.setColor(Color.WHITE);
        thumb.setStroke(dp(c, 3), Color.BLACK);
        thumb.setSize(dp(c, 22), dp(c, 30));
        thumb.setCornerRadius(dp(c, 6));
        sb.setThumb(thumb);
        sb.setThumbOffset(dp(c, 2));
        sb.setMinimumHeight(dp(c, 34));
        sb.setPadding(dp(c, 12), dp(c, 8), dp(c, 12), dp(c, 8));
        sb.setSplitTrack(false);
        sb.setBackground(null);
    }
}
