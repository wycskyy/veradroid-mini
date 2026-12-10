package com.veradroid.mini;

import android.app.ActivityManager;
import android.app.Service;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.graphics.Color;
import android.graphics.PixelFormat;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.util.DisplayMetrics;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.WindowManager;
import android.widget.TextView;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * 阅读时右上角的时间和电量（#131 KT4：看久了要下拉面板才能看时间，下拉本来就卡）。
 * 设置 CLOCK_OVERLAY=1（面板“更多设置”里的“时间电量”）才开。
 * 省电：不轮询。只在系统每分钟一次的 TIME_TICK（以及改时间 / 时区）时更新一次文字，文字没变就不动，
 * 显示桥只收到这一小块的变化；窗口不可触摸、不抢焦点，点击都落到下面的应用上。
 * 只在单应用（默认微信读书）在最前面时显示；面板打开时由面板叫它先藏起来，关掉后再显示。
 */
public class StatusOverlayService extends Service {
    static final String ACTION_SHOW = "com.veradroid.mini.overlay.SHOW";
    static final String ACTION_HIDE = "com.veradroid.mini.overlay.HIDE";
    static final String ACTION_STOP = "com.veradroid.mini.overlay.STOP";
    /** 面板里刚打开开关：设置文件要等宿主处理完才更新，这几秒内不按文件里的旧值收掉自己 */
    static final String EXTRA_FORCE = "force";
    private long forceUntil = 0L;

    private WindowManager wm;
    private TextView view;
    private boolean added = false;
    private boolean hiddenByPanel = false;
    private String lastText = "";
    private int lastVis = -1;
    private boolean receiverOn = false;

    // 自己按整分钟再走一次：Android 冻着（空闲冻结 / 屏保）时错过的 TIME_TICK 不会补发，解冻后要等到下一个整分钟才更新，
    // 用户看到的时间比面板上慢一分钟（群 #391～#393 KPW3）。Handler 的到点时间在冻结期间照样过去，一解冻马上就跑
    private final Handler minuteHandler = new Handler(Looper.getMainLooper());
    private final Runnable minuteTick = new Runnable() {
        @Override
        public void run() {
            update();
            scheduleMinute();
        }
    };

    private void scheduleMinute() {
        minuteHandler.removeCallbacks(minuteTick);
        long now = System.currentTimeMillis();
        minuteHandler.postDelayed(minuteTick, 60000L - (now % 60000L) + 300L);
    }

    private final BroadcastReceiver tick = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) {
            update();
        }
    };

    /** 放在哪个角（设置 CLOCK_POS：tr 右上 / tl 左上 / br 右下 / bl 左下，#188：有人想放左下，和微信读书的章节名错开） */
    static String pos() {
        try {
            String p = KfbBridge.readSettings().get("CLOCK_POS");
            if ("tl".equals(p) || "br".equals(p) || "bl".equals(p)) return p;
        } catch (Throwable ignored) {
        }
        return "tr";
    }

    static int gravityFor(String p) {
        int v = p.startsWith("b") ? Gravity.BOTTOM : Gravity.TOP;
        int h = p.endsWith("l") ? Gravity.LEFT : Gravity.RIGHT;
        return v | h;
    }

    private String curPos = "tr";

    /** 位置改了：把已经加上的窗口挪过去 */
    private void applyPos() {
        if (!added || view == null || wm == null) return;
        String p = pos();
        if (p.equals(curPos)) return;
        try {
            WindowManager.LayoutParams lp = (WindowManager.LayoutParams) view.getLayoutParams();
            lp.gravity = gravityFor(p);
            wm.updateViewLayout(view, lp);
            curPos = p;
        } catch (Throwable ignored) {
        }
    }

    static boolean enabled() {
        try {
            return "1".equals(KfbBridge.readSettings().get("CLOCK_OVERLAY"));
        } catch (Throwable ignored) {
            return false;
        }
    }

    static void send(Context ctx, String action) {
        send(ctx, action, false);
    }

    static void send(Context ctx, String action, boolean force) {
        if (ctx == null) return;
        try {
            Intent i = new Intent(ctx, StatusOverlayService.class);
            i.setAction(action);
            if (force) i.putExtra(EXTRA_FORCE, true);
            ctx.startService(i);
        } catch (Throwable ignored) {
        }
    }

    /** 开机 / 面板关掉时调：设置开着就显示，关着就什么都不起。 */
    static void syncFromSettings(Context ctx) {
        send(ctx, enabled() ? ACTION_SHOW : ACTION_STOP);
    }

    private boolean isOn() {
        return enabled() || android.os.SystemClock.uptimeMillis() < forceUntil;
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        String a = intent != null ? intent.getAction() : null;
        if (intent != null && intent.getBooleanExtra(EXTRA_FORCE, false)) forceUntil = android.os.SystemClock.uptimeMillis() + 15000L;
        if (ACTION_STOP.equals(a) || !isOn()) {
            stopSelf();
            return START_NOT_STICKY;
        }
        if (!ensureView()) {
            stopSelf();
            return START_NOT_STICKY;
        }
        hiddenByPanel = ACTION_HIDE.equals(a);
        update();
        scheduleMinute();
        return START_STICKY;
    }

    @Override
    public void onDestroy() {
        minuteHandler.removeCallbacks(minuteTick);
        if (receiverOn) {
            try {
                unregisterReceiver(tick);
            } catch (Throwable ignored) {
            }
            receiverOn = false;
        }
        if (added && wm != null && view != null) {
            try {
                wm.removeViewImmediate(view);
            } catch (Throwable ignored) {
            }
        }
        added = false;
        super.onDestroy();
    }

    private boolean ensureView() {
        if (added) return true;
        try {
            wm = (WindowManager) getSystemService(WINDOW_SERVICE);
            DisplayMetrics dm = getResources().getDisplayMetrics();
            int sw = Math.min(dm.widthPixels, dm.heightPixels);
            float px = Math.max(16f, sw / 40f);
            view = new TextView(this);
            view.setTextSize(TypedValue.COMPLEX_UNIT_PX, px);
            view.setTextColor(Color.BLACK);
            // 底色透明（话题 #66：白底块盖在书页角上很显眼）；黑字外加一圈白色光晕，压在正文上也看得清
            view.setBackgroundColor(Color.TRANSPARENT);
            view.setShadowLayer(Math.max(3f, px / 5f), 0f, 0f, Color.WHITE);
            view.setIncludeFontPadding(false);
            int pad = Math.round(px / 4f);
            view.setPadding(pad * 2, pad, pad * 2, pad);
            view.setSingleLine(true);
            WindowManager.LayoutParams lp = new WindowManager.LayoutParams(
                    WindowManager.LayoutParams.WRAP_CONTENT,
                    WindowManager.LayoutParams.WRAP_CONTENT,
                    WindowManager.LayoutParams.TYPE_SYSTEM_OVERLAY,
                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
                            | WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
                            | WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
                    PixelFormat.TRANSLUCENT);
            lp.gravity = gravityFor(pos());
            lp.x = Math.round(px / 2f);
            lp.y = Math.round(px / 4f);
            curPos = pos();
            lp.setTitle("MiniClock");
            view.setVisibility(View.GONE);
            lastVis = View.GONE;
            wm.addView(view, lp);
            added = true;
        } catch (Throwable t) {
            added = false;
            return false;
        }
        if (!receiverOn) {
            try {
                IntentFilter f = new IntentFilter(Intent.ACTION_TIME_TICK);
                f.addAction(Intent.ACTION_TIME_CHANGED);
                f.addAction(Intent.ACTION_TIMEZONE_CHANGED);
                registerReceiver(tick, f);
                receiverOn = true;
            } catch (Throwable ignored) {
            }
        }
        return true;
    }

    private boolean singleAppOnTop() {
        try {
            Map<String, String> s = KfbBridge.readSettings();
            String pkg = KfbBridge.getSingleApp(s);
            ActivityManager am = (ActivityManager) getSystemService(ACTIVITY_SERVICE);
            List<ActivityManager.RunningTaskInfo> t = am.getRunningTasks(1);
            if (t == null || t.isEmpty()) return true;
            ComponentName top = t.get(0).topActivity;
            return top == null || pkg.equals(top.getPackageName());
        } catch (Throwable ignored) {
            return true;
        }
    }

    private void update() {
        if (!added || view == null) return;
        if (!isOn()) {
            stopSelf();
            return;
        }
        applyPos();
        boolean show = !hiddenByPanel && singleAppOnTop();
        int vis = show ? View.VISIBLE : View.GONE;
        if (show) {
            String text = buildText();
            if (!text.equals(lastText)) {
                view.setText(text);
                lastText = text;
            }
        }
        if (vis != lastVis) {
            view.setVisibility(vis);
            lastVis = vis;
        }
    }

    private String buildText() {
        // 12 / 24 小时制跟系统（宿主按 TIME_12_24 设好，auto = 跟 Kindle）
        boolean h24 = true;
        try {
            h24 = android.text.format.DateFormat.is24HourFormat(this);
        } catch (Throwable ignored) {
        }
        String time = new SimpleDateFormat(h24 ? "HH:mm" : "h:mm", Locale.US).format(new Date());
        int bat = -1;
        boolean chg = false;
        try {
            Map<String, String> st = KfbBridge.readStatus(this);
            String b = st.get("battery");
            if (b != null) bat = Integer.parseInt(b.trim());
            chg = "1".equals(st.get("charging"));
        } catch (Throwable ignored) {
        }
        if (bat < 0 || bat > 100) return time;
        return time + "  " + bat + "%" + (chg ? "+" : "");
    }
}
